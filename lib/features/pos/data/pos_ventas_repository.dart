import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/postgres_service.dart';
import '../../../core/models/pos_cierre_models.dart';
import '../../../core/models/pos_models.dart';
import '../../../core/models/producto.dart';
import 'pos_comanda_models.dart';
import 'pos_dispositivo.dart';
import 'sesion_cerrada_error.dart';

class PosVentasRepository {
  PosVentasRepository(this._db);

  final PostgresService _db;

  static const Uuid _uuid = Uuid();

  /// Lanza [SesionCerradaError] si el turno no está abierto en BD.
  ///
  /// Protege contra la "terminal fantasma": una instancia de la app que sigue
  /// con la sesión en memoria después de que el turno se cerró desde otra
  /// terminal. Sin esta validación las ventas quedan huérfanas: se atribuyen
  /// a un turno cerrado (salen a nombre de otro cajero) y no entran en ningún
  /// cierre.
  Future<void> _asegurarSesionAbierta(int sesionId,
      {PostgresService? db}) async {
    if (sesionId <= 0) return;
    final rows = await (db ?? _db)
        .client
        .from('pos_sesiones')
        .select('id')
        .eq('id', sesionId)
        .isFilter('cerrada_en', null)
        .limit(1);
    if (rows.isEmpty) throw SesionCerradaError(sesionId);
  }

  // Comandas

  /// Guarda (crea o actualiza) la comanda abierta de una mesa/habitación.
  ///
  /// Si la base de datos todavía no tiene la columna `pos_comandas.habitaciones`
  /// (migración pendiente), la comanda **igual se guarda**: se reintenta la
  /// transacción sin esa columna y se avisa por [onAviso] para que la UI lo
  /// muestre. Un error de columna inexistente aborta la transacción completa,
  /// por eso el reintento abre una transacción nueva.
  Future<int> guardarComanda(
    int sesionId,
    List<Map<String, dynamic>> items,
    double total, {
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    String? habitaciones, // 'Particular' | '101, 103' | null
    void Function(String aviso)? onAviso,
  }) async {
    int id;
    try {
      id = await _guardarComandaTx(
        sesionId,
        items,
        total,
        mesaId: mesaId,
        habitacionId: habitacionId,
        usuarioId: usuarioId,
        habitaciones: habitaciones,
      );
    } catch (e) {
      // Sin etiqueta no hay nada que perder: se propaga el error original.
      if (habitaciones == null || !_faltaColumnaHabitaciones(e)) rethrow;

      id = await _guardarComandaTx(
        sesionId,
        items,
        total,
        mesaId: mesaId,
        habitacionId: habitacionId,
        usuarioId: usuarioId,
      );
      onAviso?.call(
        'Comanda guardada sin la etiqueta de cliente ("$habitaciones"): '
        'falta la columna pos_comandas.habitaciones en la base de datos. '
        'Aplique la migración 20261114000000_pos_comandas_habitaciones.sql '
        'para recuperarla.',
      );
    }
    return id;
  }

  /// Marca la comanda como impresa para cocina (el home deja de resaltarla
  /// como "Nueva" y la muestra "En cocina" en todas las terminales).
  ///
  /// También actualiza `updated_at`: el polling de `pos_comandas` detecta
  /// cambios por la firma `COUNT(*) + MAX(GREATEST(updated_at, created_at))`,
  /// así que sin ese toque las demás terminales no verían la marca hasta el
  /// próximo cambio de la comanda.
  ///
  /// Devuelve `false` si la base todavía no tiene la columna `impresa_en`;
  /// en ese caso la impresión ya se hizo y solo se pierde la marca visual.
  Future<bool> marcarComandaImpresa(int comandaId) async {
    if (comandaId <= 0) return false;
    try {
      final ahora = DateTime.now().toIso8601String();
      await _db.updateById('pos_comandas', comandaId, {
        'impresa_en': ahora,
        'updated_at': ahora,
      });
      return true;
    } catch (e) {
      debugPrint('[pos] no se pudo marcar la comanda como impresa: $e');
      return false;
    }
  }

  /// `true` si [e] es el error de PostgreSQL por columna inexistente
  /// `pos_comandas.habitaciones` (código `42703` / `undefined_column`).
  static bool _faltaColumnaHabitaciones(Object e) {
    final txt = e.toString().toLowerCase();
    if (!txt.contains('habitaciones')) return false;
    return txt.contains('42703') ||
        txt.contains('undefined_column') ||
        txt.contains('does not exist') ||
        txt.contains('no existe');
  }

  Future<int> _guardarComandaTx(
    int sesionId,
    List<Map<String, dynamic>> items,
    double total, {
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    String? habitaciones,
  }) async {
    if (sesionId == 0) return -1;
    final itemsJson = jsonEncode(items);
    final now = DateTime.now().toIso8601String();

    return _db.transaction<int>((tx) async {
      await _asegurarSesionAbierta(sesionId, db: tx);

      if (mesaId != null) {
        await tx.executeSql(
          'SELECT id FROM pos_mesas WHERE id = \$1 FOR UPDATE',
          params: [mesaId],
        );
      } else if (habitacionId != null) {
        await tx.executeSql(
          'SELECT id FROM habitaciones WHERE id = \$1 FOR UPDATE',
          params: [habitacionId],
        );
      }

      Map<String, dynamic>? existente;
      if (mesaId != null) {
        final rows = await tx.client
            .from('pos_comandas')
            .select()
            .eq('mesa_id', mesaId)
            .eq('estado', 'abierta')
            .order('id', ascending: false)
            .limit(1);
        if (rows.isNotEmpty) existente = rows.first;
      } else if (habitacionId != null) {
        final rows = await tx.client
            .from('pos_comandas')
            .select()
            .eq('habitacion_id', habitacionId)
            .eq('estado', 'abierta')
            .order('id', ascending: false)
            .limit(1);
        if (rows.isNotEmpty) existente = rows.first;
      }

      if (existente != null) {
        final id = existente['id'] as int;
        final itemsJsonViejo = existente['items_json'] as String?;
        final totalViejo = (existente['total'] as num?)?.toDouble();
        final contenidoCambio =
            itemsJsonViejo != itemsJson || totalViejo != total;
        if (contenidoCambio) {
          try {
            await tx.executeSql(
              'UPDATE pos_comandas SET impresa_en = NULL '
              'WHERE id = \$1 AND impresa_en IS NOT NULL',
              params: [id],
            );
          } catch (e) {
            debugPrint('[pos] no se pudo reiniciar la marca de cocina: $e');
          }
        }
        await tx.updateById('pos_comandas', id, {
          'items_json': itemsJson,
          'total': total,
          'usuario_id': usuarioId,
          if (habitaciones != null) 'habitaciones': habitaciones,
          'updated_at': now,
        });
        return id;
      }

      final syncUuid = _uuid.v4();
      return tx.insert('pos_comandas', {
        'sesion_id': sesionId,
        'usuario_id': usuarioId,
        'mesa_id': mesaId,
        'habitacion_id': habitacionId,
        if (habitaciones != null) 'habitaciones': habitaciones,
        'estado': 'abierta',
        'total': total,
        'items_json': itemsJson,
        'sync_uuid': syncUuid,
        'created_at': now,
      });
    });
  }

  Future<PosComanda?> getComanda(int id) async {
    final rows =
        await _db.client.from('pos_comandas').select().eq('id', id).limit(1);
    return rows.isEmpty ? null : PosComanda.fromMap(rows.first);
  }

  Future<PosComanda?> getComandaAbierta(
      {int? mesaId, int? habitacionId}) async {
    if (mesaId != null) {
      final rows = await _db.client
          .from('pos_comandas')
          .select()
          .eq('mesa_id', mesaId)
          .eq('estado', 'abierta')
          .order('id', ascending: false)
          .limit(1);
      return rows.isEmpty ? null : PosComanda.fromMap(rows.first);
    }
    if (habitacionId != null) {
      final rows = await _db.client
          .from('pos_comandas')
          .select()
          .eq('habitacion_id', habitacionId)
          .eq('estado', 'abierta')
          .order('id', ascending: false)
          .limit(1);
      return rows.isEmpty ? null : PosComanda.fromMap(rows.first);
    }
    return null;
  }

  Future<List<PosComanda>> getComandasAbiertas() async {
    final rows = await _db.client
        .from('pos_comandas')
        .select()
        .eq('estado', 'abierta') as List<Map<String, dynamic>>;
    return rows.map(PosComanda.fromMap).toList();
  }

  Future<List<ComandaActiva>> getComandasActivas() async {
    final comandas = await _db.client
        .from('pos_comandas')
        .select()
        .eq('estado', 'abierta')
        .order('updated_at', ascending: false);

    final mesaIds = <int>[];
    final habIds = <int>[];
    for (final c in comandas) {
      final mesaId = c['mesa_id'] as int?;
      final habId = c['habitacion_id'] as int?;
      if (mesaId != null) mesaIds.add(mesaId);
      if (habId != null) habIds.add(habId);
    }
    // Resolver mesas/habitaciones en 2 queries en lote (evita 1 query por
    // comanda; se ejecuta cada 5s con el polling de comandas).
    final mesas = <int, Map<String, dynamic>>{};
    if (mesaIds.isNotEmpty) {
      final rows = await _db.client
          .from('pos_mesas')
          .select('id, nombre, numero')
          .inFilter('id', mesaIds);
      for (final m in rows) {
        mesas[m['id'] as int] = m;
      }
    }
    final habitaciones = <int, Map<String, dynamic>>{};
    if (habIds.isNotEmpty) {
      final rows = await _db.client
          .from('habitaciones')
          .select('id, numero')
          .inFilter('id', habIds);
      for (final h in rows) {
        habitaciones[h['id'] as int] = h;
      }
    }

    final result = <ComandaActiva>[];
    for (final c in comandas) {
      String etiqueta;
      final mesaId = c['mesa_id'] as int?;
      final habId = c['habitacion_id'] as int?;
      final cId = c['id'] as int;
      final cTotal = (c['total'] as num? ?? 0).toDouble();
      final cItemsJson = c['items_json'] as String?;

      if (mesaId != null) {
        final m = mesas[mesaId];
        final nombre = m?['nombre'] as String?;
        etiqueta = (nombre != null && nombre.isNotEmpty)
            ? nombre
            : 'Mesa ${m?['numero'] ?? mesaId}';
      } else if (habId != null) {
        etiqueta = 'Hab ${habitaciones[habId]?['numero'] ?? habId}';
      } else {
        etiqueta = 'Comanda #$cId';
      }
      var items = 0;
      if (cItemsJson != null) {
        try {
          items = (jsonDecode(cItemsJson) as List).length;
        } catch (_) {}
      }
      // La migración define la columna como TEXT, pero si en producción se
      // creó como timestamp el driver devuelve DateTime: se aceptan ambos.
      final impresaRaw = c['impresa_en'];
      final DateTime? impresaEn;
      if (impresaRaw is DateTime) {
        impresaEn = impresaRaw;
      } else if (impresaRaw is String && impresaRaw.isNotEmpty) {
        impresaEn = DateTime.tryParse(impresaRaw)?.toLocal();
      } else {
        impresaEn = null;
      }
      // La migración define updated_at como timestamp; el driver puede
      // devolver DateTime o String.
      final updatedRaw = c['updated_at'];
      final DateTime? updatedAt;
      if (updatedRaw is DateTime) {
        updatedAt = updatedRaw;
      } else if (updatedRaw is String && updatedRaw.isNotEmpty) {
        updatedAt = DateTime.tryParse(updatedRaw)?.toLocal();
      } else {
        updatedAt = null;
      }
      result.add((
        comandaId: cId,
        etiqueta: etiqueta,
        total: cTotal,
        items: items,
        mesaId: mesaId,
        habitacionId: habId,
        impresaEn: impresaEn,
        updatedAt: updatedAt,
      ));
    }
    // Orden de prioridad visual: primero las que nunca se imprimieron, luego
    // las que se imprimieron pero se editaron después (modificada), y al final
    // las que están "En cocina" sin cambios pendientes.
    final porImprimir = <ComandaActiva>[];
    final modificadas = <ComandaActiva>[];
    final enCocina = <ComandaActiva>[];
    for (final c in result) {
      if (c.impresaEn == null) {
        porImprimir.add(c);
      } else if (c.updatedAt != null && c.updatedAt!.isAfter(c.impresaEn!)) {
        modificadas.add(c);
      } else {
        enCocina.add(c);
      }
    }
    return [...porImprimir, ...modificadas, ...enCocina];
  }

  Future<Set<int>> getMesasOcupadas() async {
    final rows = await _db.client
        .from('pos_comandas')
        .select('mesa_id')
        .eq('estado', 'abierta')
        .not('mesa_id', 'is', null);
    return {for (final c in rows) c['mesa_id'] as int};
  }

  Future<Set<int>> getHabitacionesOcupadas() async {
    final rows = await _db.client
        .from('pos_comandas')
        .select('habitacion_id')
        .eq('estado', 'abierta')
        .not('habitacion_id', 'is', null);
    return {for (final c in rows) c['habitacion_id'] as int};
  }

  /// IDs de habitaciones que tienen cuentas pendientes (deudas no pagadas) en
  /// su reserva activa. Se usa para marcar la tarjeta en el grid del POS.
  Future<Set<int>> getHabitacionesConCuentasPendientes() async {
    final rows = await _db.client
        .from('hosteleria_cuentas')
        .select('reserva_id')
        .eq('tipo', 'deuda')
        .eq('estado', 'pendiente')
        .not('reserva_id', 'is', null);
    final reservaIds = <int>{
      for (final r in rows)
        if (r['reserva_id'] is int) r['reserva_id'] as int,
    };
    if (reservaIds.isEmpty) return const {};

    // Obtener los habitacion_id de esas reservas activas (ocupadas)
    final habIds = <int>{};
    for (final reservaId in reservaIds) {
      final resRows = await _db.client
          .from('hosteleria_reservas')
          .select('habitacion_id')
          .eq('id', reservaId)
          .eq('estado', 'ocupada')
          .limit(1);
      if (resRows.isNotEmpty && resRows.first['habitacion_id'] is int) {
        habIds.add(resRows.first['habitacion_id'] as int);
      }
    }
    return habIds;
  }

  Future<void> cambiarEstadoComanda(int comandaId, String estado) async {
    final ahora = DateTime.now().toIso8601String();
    await _db.updateById('pos_comandas', comandaId, {
      'estado': estado,
      'updated_at': ahora,
    });
  }

  Future<void> cerrarComanda(int comandaId) {
    // Modo desarrollador: comanda fake, sin escritura
    if (comandaId < 0) return Future.value();
    return cambiarEstadoComanda(comandaId, 'cerrada');
  }

  /// Deja la comanda como cuenta pendiente en Hostelería: descuenta inventario,
  /// cierra la comanda sin crear venta y registra una deuda en
  /// `hosteleria_cuentas` asociada a la reserva/ocupante de la habitación.
  ///
  /// Requiere que la habitación tenga una reserva en estado `ocupada`.
  /// Devuelve el ID de la cuenta creada en `hosteleria_cuentas`.
  Future<int> dejarComoCuentaPendiente({
    required int comandaId,
    required int habitacionId,
    required int sesionId,
    required int usuarioId,
    required List<Map<String, dynamic>> items,
    required double total,
  }) async {
    // Modo desarrollador: sin escritura en BD
    if (sesionId == 0) return -1;
    if (comandaId < 0) throw ArgumentError('Comanda inválida');

    // Filtrar items de tipo 'cuenta_pendiente' (ya son deudas en Hostelería,
    // no se vuelven a dejar como cuenta pendiente para evitar duplicados)
    final itemsSinCuentasPendientes = items
        .where((i) => (i['tipo'] as String?) != 'cuenta_pendiente')
        .toList();
    final totalSinCuentasPendientes = itemsSinCuentasPendientes.fold<double>(
        0,
        (s, i) =>
            s + ((i['cantidad'] as num? ?? 1) * (i['precio'] as num? ?? 0)));

    // 1. Verificar reserva activa (ocupada) en la habitación y obtener huesped_id/reserva_id
    final resRows = await _db.client
        .from('hosteleria_reservas')
        .select('id, huesped_id')
        .eq('habitacion_id', habitacionId)
        .eq('estado', 'ocupada')
        .order('fecha_inicio', ascending: false)
        .limit(1);
    if (resRows.isEmpty) {
      // Obtener el número de habitación para mostrarlo en el error en lugar del ID interno.
      final habRows = await _db.client
          .from('habitaciones')
          .select('numero')
          .eq('id', habitacionId)
          .limit(1);
      final habNumero = habRows.isNotEmpty
          ? (habRows.first['numero'] as String?)
          : '$habitacionId';
      throw Exception('La habitación $habNumero no tiene una reserva ocupada. '
          'No se puede cargar la cuenta al huésped.');
    }
    final reservaId = resRows.first['id'] as int;
    final huespedId = resRows.first['huesped_id'] as int;

    // 2. Aplicar movimientos de inventario (igual que al cobrar)
    final movs = await resolverMovimientosVenta(itemsSinCuentasPendientes);
    final now = DateTime.now().toIso8601String();
    for (final mov in movs) {
      final productoId = mov['producto_id'] as int;
      final cantidad = (mov['cantidad'] as num).toDouble();
      final almacen = (mov['almacen'] as String?)?.trim() ?? 'principal';

      final exRows = await _db.client
          .from('existencias')
          .select('id, cantidad')
          .eq('producto_id', productoId)
          .eq('almacen', almacen)
          .limit(1);
      final cantAnterior = exRows.isNotEmpty
          ? (exRows.first['cantidad'] as num? ?? 0).toDouble()
          : 0.0;
      final cantNueva = cantAnterior - cantidad;

      await _db.insert('movimientos', {
        'producto_id': productoId,
        'venta_id': null, // no hay venta cobrada
        'venta_sync_uuid': null,
        'tipo': 'consumo_habitacion', // tipo específico para distinguir
        'cantidad': cantidad,
        'cantidad_anterior': cantAnterior,
        'cantidad_nueva': cantNueva,
        'peso_total': 0,
        'registrado_por': 'POS → Hostelería',
        'observaciones':
            'Consumo habitación $habitacionId → cuenta huésped #$huespedId',
        'almacen': almacen,
        'fecha_movimiento': now,
        'created_at': now,
      });
      if (exRows.isNotEmpty) {
        await _db.updateById(
            'existencias', exRows.first['id'] as int, {'cantidad': cantNueva});
      }
    }

    // 3. Insertar deuda en hosteleria_cuentas
    final cuentaId = await _db.insert('hosteleria_cuentas', {
      'huesped_id': huespedId,
      'reserva_id': reservaId,
      'tipo': 'deuda',
      'descripcion':
          'Consumo POS habitación $habitacionId (comanda #$comandaId)',
      'monto': totalSinCuentasPendientes,
      'monto_original': totalSinCuentasPendientes,
      'monto_pendiente': totalSinCuentasPendientes,
      'pago_id': null,
      'referencia': 'POS-$comandaId',
      'estado': 'pendiente',
      'creado_en': now,
    });

    // 4. Cerrar la comanda sin crear venta, dejando guardados en la comanda
    // exactamente los consumos nuevos que descontaron inventario y se cargaron
    // al huésped (sin deudas previas integradas). Así "Ver comanda" y el cierre
    // de turno leen los mismos ítems aunque la comanda ya estuviera guardada.
    await _db.updateById('pos_comandas', comandaId, {
      'estado': 'cerrada',
      'items_json': jsonEncode(itemsSinCuentasPendientes),
      'total': totalSinCuentasPendientes,
      'updated_at': now,
    });

    // 5. Invalidar caché de ocupación
    // (El llamador hará ref.invalidate de providers)

    return cuentaId;
  }

  /// Obtiene las cuentas pendientes (deudas no pagadas) de la reserva activa
  /// de una habitación, para que el mesonero del POS pueda verlas y cobrarlas.
  ///
  /// Busca la reserva en estado `ocupada` de la habitación y devuelve todas
  /// las cuentas de tipo `deuda` con `estado = 'pendiente'` vinculadas a ella.
  /// Las cuentas generadas desde el POS llevan `referencia = 'POS-<comandaId>'`.
  Future<List<CuentaPendienteResumen>> getCuentasPendientesHabitacion(
    int habitacionId,
  ) async {
    // 1. Obtener la reserva activa (ocupada) de la habitación
    final resRows = await _db.client
        .from('hosteleria_reservas')
        .select('id, huesped_id')
        .eq('habitacion_id', habitacionId)
        .eq('estado', 'ocupada')
        .order('fecha_inicio', ascending: false)
        .limit(1);
    if (resRows.isEmpty) return const [];

    final reservaId = resRows.first['id'] as int;
    final huespedId = resRows.first['huesped_id'] as int;

    // 2. Obtener el número de habitación
    final habRows = await _db.client
        .from('habitaciones')
        .select('numero')
        .eq('id', habitacionId)
        .limit(1);
    final habitacionNumero =
        habRows.isNotEmpty ? (habRows.first['numero'] as String? ?? '') : '';

    // 3. Obtener el nombre del huésped
    final huesRows = await _db.client
        .from('hosteleria_huespedes')
        .select('nombre')
        .eq('id', huespedId)
        .limit(1);
    final huespedNombre =
        huesRows.isNotEmpty ? (huesRows.first['nombre'] as String? ?? '') : '';

    // 4. Obtener cuentas pendientes de esa reserva
    final rows = await _db.client
        .from('hosteleria_cuentas')
        .select()
        .eq('reserva_id', reservaId)
        .eq('tipo', 'deuda')
        .eq('estado', 'pendiente')
        .order('creado_en', ascending: false);

    return [
      for (final r in rows)
        CuentaPendienteResumen(
          cuentaId: r['id'] as int,
          habitacionNumero: habitacionNumero,
          huespedNombre: huespedNombre,
          descripcion: (r['descripcion'] as String? ?? ''),
          montoPendiente:
              ((r['monto_pendiente'] as num? ?? r['monto'] as num?) ?? 0)
                  .toDouble(),
          referenciaPos: r['referencia'] as String?,
          creadoEn: r['creado_en'] != null
              ? DateTime.tryParse(r['creado_en'].toString())?.toLocal()
              : null,
        ),
    ];
  }

  Future<void> eliminarComanda(int comandaId) async {
    await _db.deleteById('pos_comandas', comandaId);
  }

  // Ventas

  Future<int> siguienteCorrelativo() async {
    final rows = await _db.client.from('pos_ventas').select('correlativo')
        as List<Map<String, dynamic>>;
    if (rows.isEmpty) return 1;
    final max = rows.fold<int>(
        0,
        (m, r) =>
            (r['correlativo'] as int? ?? 0) > m ? r['correlativo'] as int : m);
    return max + 1;
  }

  Future<int> registrarVenta(
    int correlativo,
    double total,
    List<Map<String, dynamic>> items, {
    int? comandaId,
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    int? sesionId,
    int? ventaAnulaId,
    double? tasaBs,
  }) async {
    // Modo desarrollador: sin escritura en BD
    if (sesionId != null && sesionId == 0) return -2;
    // Cobrar/emitir ticket solo se permite en la PC principal (con impresora).
    // Defensa en profundidad: la UI ya oculta el cobro en Android.
    if (!puedeCobrar) {
      throw Exception(
          'Cobrar solo está disponible en la PC principal (con impresora).');
    }
    // El turno debe seguir vivo en BD (otra terminal pudo haberlo cerrado):
    // si no, la venta quedaría huérfana en un turno ya cerrado.
    await _asegurarSesionAbierta(sesionId ?? 0);
    final now = DateTime.now().toIso8601String();
    final syncUuid = _uuid.v4();

    String? comandaSyncUuid;
    if (comandaId != null) {
      final c = await getComanda(comandaId);
      comandaSyncUuid = c?.syncUuid;
    }
    String? ventaAnulaSyncUuid;
    if (ventaAnulaId != null) {
      final rows = await _db.client
          .from('pos_ventas')
          .select('sync_uuid')
          .eq('id', ventaAnulaId)
          .limit(1);
      ventaAnulaSyncUuid =
          rows.isNotEmpty ? rows.first['sync_uuid'] as String? : null;
    }

    return await _db.insert('pos_ventas', {
      'comanda_id': comandaId,
      'correlativo': correlativo,
      'total': total,
      'items_json': jsonEncode(items),
      'mesa_id': mesaId,
      'habitacion_id': habitacionId,
      'usuario_id': usuarioId,
      'sesion_id': sesionId,
      'estado': 'vigente',
      'venta_anula_id': ventaAnulaId,
      'tasa_bs': tasaBs,
      'sync_uuid': syncUuid,
      'comanda_sync_uuid': comandaSyncUuid,
      'venta_anula_sync_uuid': ventaAnulaSyncUuid,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> aplicarMovimientosVenta(
    int ventaId,
    List<Map<String, dynamic>> movimientos, {
    String? registradoPor,
  }) async {
    // Modo desarrollador: venta fake, sin escritura
    if (ventaId < 0) return;
    final vsRows = await _db.client
        .from('pos_ventas')
        .select('sync_uuid')
        .eq('id', ventaId)
        .limit(1);
    final vsu =
        vsRows.isNotEmpty ? vsRows.first['sync_uuid'] as String? ?? '' : '';
    final now = DateTime.now().toIso8601String();

    for (final mov in movimientos) {
      final productoId = mov['producto_id'] as int?;
      final cantidad = (mov['cantidad'] as num?)?.toDouble() ?? 0;
      final almacen = (mov['almacen'] as String?)?.trim() ?? 'principal';
      if (productoId == null || cantidad <= 0) continue;

      final exRows = await _db.client
          .from('existencias')
          .select('cantidad')
          .eq('producto_id', productoId)
          .eq('almacen', almacen)
          .limit(1);
      final cantAnterior = exRows.isNotEmpty
          ? (exRows.first['cantidad'] as num? ?? 0).toDouble()
          : 0.0;
      final cantNueva = cantAnterior - cantidad;
      var obs = 'Venta #$ventaId';
      if (mov['producto_nombre'] != null) obs += ' - ${mov['producto_nombre']}';
      if (cantNueva < 0) obs += ' [STOCK INSUFICIENTE]';

      await _db.insert('movimientos', {
        'producto_id': productoId,
        'venta_id': ventaId,
        'venta_sync_uuid': vsu.isEmpty ? null : vsu,
        'tipo': 'venta',
        'cantidad': cantidad,
        'cantidad_anterior': cantAnterior,
        'cantidad_nueva': cantNueva,
        'peso_total': 0,
        'registrado_por': registradoPor,
        'observaciones': obs,
        'almacen': almacen,
        'fecha_movimiento': now,
        'created_at': now,
      });
      if (exRows.isNotEmpty) {
        final exId = await _db.client
            .from('existencias')
            .select('id')
            .eq('producto_id', productoId)
            .eq('almacen', almacen)
            .limit(1);
        if (exId.isNotEmpty) {
          await _db.updateById('existencias', exId.first['id'] as int, {
            'cantidad': cantNueva,
          });
        }
      }
    }
  }

  Future<void> anularVenta(int ventaId,
      {String? anuladaPor, String motivo = 'Correccion'}) async {
    if (ventaId < 0) return;
    final now = DateTime.now().toIso8601String();
    await _db.updateById('pos_ventas', ventaId, {
      'estado': 'anulada',
      'motivo_anulacion': motivo,
      'anulada_por': anuladaPor,
      'anulada_en': now,
      'updated_at': now,
    });
  }

  Future<void> revertirMovimientosVenta(int ventaId,
      {String? registradoPor}) async {
    if (ventaId < 0) return;
    final vsRows = await _db.client
        .from('pos_ventas')
        .select('sync_uuid')
        .eq('id', ventaId)
        .limit(1);
    final vsu =
        vsRows.isNotEmpty ? vsRows.first['sync_uuid'] as String? ?? '' : '';
    final movs = await _db.client
        .from('movimientos')
        .select()
        .eq('venta_id', ventaId)
        .eq('tipo', 'venta');
    final now = DateTime.now().toIso8601String();

    for (final m in movs) {
      final productoId = m['producto_id'] as int;
      final almacen = (m['almacen'] as String?) ?? 'principal';
      final cantidad = (m['cantidad'] as num?)?.toDouble() ?? 0;
      if (cantidad <= 0) continue;

      final exRows = await _db.client
          .from('existencias')
          .select('id, cantidad')
          .eq('producto_id', productoId)
          .eq('almacen', almacen)
          .limit(1);
      final cantAnterior = exRows.isNotEmpty
          ? (exRows.first['cantidad'] as num?)?.toDouble() ?? 0
          : 0.0;
      final cantNueva = cantAnterior + cantidad;

      await _db.insert('movimientos', {
        'producto_id': productoId,
        'venta_id': ventaId,
        'venta_sync_uuid': vsu.isEmpty ? null : vsu,
        'tipo': 'devolucion',
        'cantidad': cantidad,
        'cantidad_anterior': cantAnterior,
        'cantidad_nueva': cantNueva,
        'peso_total': 0,
        'registrado_por': registradoPor,
        'observaciones': 'Devolucion venta #$ventaId',
        'almacen': almacen,
        'fecha_movimiento': now,
        'created_at': now,
      });
      if (exRows.isNotEmpty) {
        await _db.updateById('existencias', exRows.first['id'] as int, {
          'cantidad': cantNueva,
        });
      }
    }
  }

  Future<void> eliminarVentaYMovimientos(int ventaId) async {
    final movs = await _db.client
        .from('movimientos')
        .select('id, producto_id, cantidad, cantidad_anterior, almacen')
        .eq('venta_id', ventaId);
    for (final m in movs) {
      final productoId = m['producto_id'] as int;
      final almacen = (m['almacen'] as String?) ?? 'principal';
      // Restaurar el stock al valor PREVIO a la venta (`cantidad_anterior`).
      // Antes se escribía la cantidad vendida, corrompiendo el saldo: el stock
      // quedaba con el valor de la última venta y la venta siguiente leía ese
      // "inicial" erróneo (pérdida silenciosa de existencias).
      final cantidad = (m['cantidad'] as num?)?.toDouble() ?? 0;
      final anterior = (m['cantidad_anterior'] as num?)?.toDouble();
      final exRows = await _db.client
          .from('existencias')
          .select('id, cantidad')
          .eq('producto_id', productoId)
          .eq('almacen', almacen)
          .limit(1);
      if (exRows.isNotEmpty) {
        // anterior nulo (datos sin el campo): devolver el stock sumando la venta.
        final restaurado = anterior ??
            (((exRows.first['cantidad'] as num?)?.toDouble() ?? 0) + cantidad);
        await _db.updateById('existencias', exRows.first['id'] as int, {
          'cantidad': restaurado,
        });
      }
    }
    await _db.deleteWhere('movimientos', {'venta_id': ventaId});
    await _db.deleteById('pos_ventas', ventaId);
  }

  Future<List<PosVenta>> getVentas({int limit = 200, int? beforeId}) async {
    var query = _db.client.from('pos_ventas').select();
    if (beforeId != null) query = query.lt('id', beforeId);
    final rows = await query.order('id', ascending: false).limit(limit)
        as List<Map<String, dynamic>>;
    return rows.map(PosVenta.fromMap).toList();
  }

  Future<({int cantidad, double total})> getVentasHoy() async {
    final hoy = DateTime.now();
    final inicio = DateTime(hoy.year, hoy.month, hoy.day).toIso8601String();
    final rows = await _db.client
        .from('pos_ventas')
        .select('total')
        .eq('estado', 'vigente')
        .gte('created_at', inicio);
    final lista = rows as List<Map<String, dynamic>>;
    var total = 0.0;
    for (final v in lista) {
      total += (v['total'] as num? ?? 0).toDouble();
    }
    return (cantidad: lista.length, total: total);
  }

  /// Resumen de ventas vigentes de una sesión/turno específica
  Future<({int cantidad, double total})> getVentasDeSesion(int sesionId) async {
    final rows = await _db.client
        .from('pos_ventas')
        .select('total')
        .eq('estado', 'vigente')
        .eq('sesion_id', sesionId);
    final lista = rows as List<Map<String, dynamic>>;
    var total = 0.0;
    for (final v in lista) {
      total += (v['total'] as num? ?? 0).toDouble();
    }
    return (cantidad: lista.length, total: total);
  }

  Future<PosVenta?> getVenta(int id) async {
    final rows =
        await _db.client.from('pos_ventas').select().eq('id', id).limit(1);
    return rows.isEmpty ? null : PosVenta.fromMap(rows.first);
  }

  Future<List<PosVenta>> getVentasPorSesion(int sesionId) async {
    final rows = await _db.client
        .from('pos_ventas')
        .select()
        .eq('sesion_id', sesionId)
        .order('id', ascending: false) as List<Map<String, dynamic>>;
    return rows.map(PosVenta.fromMap).toList();
  }

  Future<Map<int, int>> getVentasCorrelativos(List<int> ids) async {
    if (ids.isEmpty) return {};
    final rows = await _db.client
        .from('pos_ventas')
        .select('id, correlativo')
        .filter('id', 'in', ids);
    return {
      for (final v in rows)
        if (v['correlativo'] != null) v['id'] as int: v['correlativo'] as int,
    };
  }

  Future<PosVenta?> getVentaAnuladaPorComanda(int comandaId) async {
    final rows = await _db.client
        .from('pos_ventas')
        .select()
        .eq('comanda_id', comandaId)
        .eq('estado', 'anulada')
        .order('id', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : PosVenta.fromMap(rows.first);
  }

  Future<PosVenta?> getUltimaVentaVigente() async {
    final rows = await _db.client
        .from('pos_ventas')
        .select()
        .eq('estado', 'vigente')
        .order('id', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : PosVenta.fromMap(rows.first);
  }

  Future<void> reabrirComanda(int comandaId) =>
      cambiarEstadoComanda(comandaId, 'abierta');

  Future<Producto?> getProductoById(int productoId) async {
    final rows = await _db.client
        .from('productos')
        .select()
        .eq('id', productoId)
        .limit(1);
    return rows.isEmpty ? null : Producto.fromMap(rows.first);
  }

  Future<
      List<
          ({
            int id,
            int platoId,
            int productoId,
            double cantidad,
            String unidad,
            String nombre
          })>> getPlatoIngredientes(int platoId) async {
    final rows = await _db.client
        .from('plato_ingredientes')
        .select()
        .eq('plato_id', platoId);
    final nombres = <int, String>{};
    for (final r in rows) {
      final pid = r['producto_id'] as int;
      final p = await getProductoById(pid);
      nombres[pid] = p?.nombre ?? 'Producto #$pid';
    }
    return [
      for (final r in rows)
        (
          id: r['id'] as int,
          platoId: r['plato_id'] as int,
          productoId: r['producto_id'] as int,
          cantidad: (r['cantidad'] as num?)?.toDouble() ?? 0,
          unidad: (r['unidad'] as String?) ?? 'unidad',
          nombre: nombres[r['producto_id'] as int] ?? '?',
        ),
    ];
  }

  Future<List<Map<String, dynamic>>> resolverMovimientosVenta(
      List<Map<String, dynamic>> items) async {
    final acumulado = <(int, String), Map<String, dynamic>>{};

    void acumular(
        int productoId, String nombre, double cantidad, String almacen) {
      final key = (productoId, almacen);
      final m = acumulado.putIfAbsent(
          key,
          () => {
                'producto_id': productoId,
                'producto_nombre': nombre,
                'cantidad': 0.0,
                'almacen': almacen,
              });
      m['cantidad'] = (m['cantidad'] as double) + cantidad;
    }

    Future<void> acumularIngredientes(int platoId, double cant) async {
      final ing = await getPlatoIngredientes(platoId);
      for (final i in ing) {
        acumular(i.productoId, i.nombre, i.cantidad * cant, 'restaurante');
      }
    }

    for (final item in items) {
      final pid = item['id'] as int?;
      final cant = (item['cantidad'] as num?)?.toDouble() ?? 1;
      if (pid == null) continue;

      final tipo = (item['tipo'] as String? ?? '').toLowerCase();
      if (tipo == 'cuenta_pendiente') continue;

      if (tipo == 'producto') {
        // Producto simple: consultar tabla productos
        final prod = await getProductoById(pid);
        acumular(pid, prod?.nombre ?? 'Producto #$pid', cant, 'restaurante');
      } else if (tipo == 'plato' || tipo == 'contorno') {
        // Plato o contorno compuesto: desglosar ingredientes de la tabla platos
        await acumularIngredientes(pid, cant);
      } else {
        // Fallback: intentar como producto, si no existe tratar como plato
        final prod = await getProductoById(pid);
        if (prod != null) {
          acumular(pid, prod.nombre, cant, 'restaurante');
        } else {
          await acumularIngredientes(pid, cant);
        }
      }

      final cids = <int>[
        ...?((item['contorno_ids'] as List?)
            ?.cast<num>()
            .map((n) => n.toInt())),
      ];
      final cantidades = (item['contorno_cantidades'] as List?) ?? const [];
      for (var i = 0; i < cids.length; i++) {
        final porcion = i < cantidades.length
            ? ((cantidades[i] as num?)?.toDouble() ?? 1)
            : 1;
        await acumularIngredientes(cids[i], cant * porcion);
      }
    }
    return acumulado.values.toList();
  }

  Future<List<Map<String, dynamic>>> getMovimientosVenta(int ventaId) async {
    final rows = await _db.client
        .from('movimientos')
        .select()
        .eq('venta_id', ventaId)
        .eq('tipo', 'venta');
    final result = <Map<String, dynamic>>[];
    for (final m in rows) {
      final pid = m['producto_id'] as int;
      final p = await getProductoById(pid);
      result.add({
        'producto_id': pid,
        'cantidad': (m['cantidad'] as num?)?.toDouble() ?? 0,
        'almacen': m['almacen'],
        'producto_nombre': p?.nombre ?? 'Producto #$pid',
      });
    }
    result.sort((a, b) => (a['producto_nombre'] as String)
        .compareTo(b['producto_nombre'] as String));
    return result;
  }

  static DateTime? _fechaLocal(dynamic valor) {
    if (valor == null) return null;
    if (valor is DateTime) return valor.toLocal();
    return DateTime.tryParse(valor.toString())?.toLocal();
  }

  static final RegExp _refComandaPos = RegExp(r'^POS-(\d+)$');
  static final RegExp _descComandaPos = RegExp(r'\(comanda #(\d+)\)');

  static int? _comandaIdDeCuenta(Map<String, dynamic> cuenta) {
    final ref = (cuenta['referencia'] as String? ?? '').trim();
    final mRef = _refComandaPos.firstMatch(ref);
    if (mRef != null) return int.tryParse(mRef.group(1)!);
    // Las cuentas cobradas desde Hostelería pierden la referencia `POS-...`
    // (pasan a `PAGO-...`), pero conservan la descripción original.
    final desc = cuenta['descripcion'] as String? ?? '';
    final mDesc = _descComandaPos.firstMatch(desc);
    if (mDesc != null) return int.tryParse(mDesc.group(1)!);
    return null;
  }

  static List<Map<String, dynamic>> _itemsSinCuentasPendientes(
      String? itemsJson) {
    if (itemsJson == null || itemsJson.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(itemsJson);
      if (decoded is! List) return const [];
      return [
        for (final raw in decoded)
          if (raw is Map && (raw['tipo'] as String?) != 'cuenta_pendiente')
            raw.map((k, v) => MapEntry(k.toString(), v)),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Consumos de comandas dejadas como cuenta pendiente durante la franja del
  /// turno (`[abierta_en, hasta)` según `hosteleria_cuentas.creado_en`).
  ///
  /// Al dejar una comanda como cuenta pendiente (`dejarComoCuentaPendiente`) se
  /// descuenta inventario de inmediato pero NO se crea fila en `pos_ventas`.
  /// Para que el cierre refleje ese consumo (y coincida con la baja de stock),
  /// se leen los ítems desde la comanda asociada a esas cuentas.
  ///
  /// Reglas para no duplicar ni arrastrar consumos de otros turnos:
  /// - La franja se mide por `creado_en` de la cuenta (momento en que salió el
  ///   stock), no por `pos_comandas.sesion_id` ni `updated_at`.
  /// - Solo comandas que siguen cerradas como cuenta pendiente: si fue
  ///   devuelta/reabierta (`estado != 'cerrada'`), se contará cuando se cobre.
  /// - Se excluye cualquier comanda que ya tenga una venta `pos_ventas` vigente
  ///   posterior (reabierta y cobrada: su consumo ya entra por `pos_ventas`).
  /// - Se procesa cada `comandaId` una sola vez aunque tenga más de una cuenta.
  Future<({List<Map<String, dynamic>> items, int comandas, double monto})>
      _cuentasPendientesDelTurno(int sesionId, {DateTime? hasta}) async {
    const vacio = (
      items: <Map<String, dynamic>>[],
      comandas: 0,
      monto: 0.0,
    );
    final sRows = await _db.client
        .from('pos_sesiones')
        .select('abierta_en, cerrada_en')
        .eq('id', sesionId)
        .limit(1);
    if (sRows.isEmpty) return vacio;
    final desde = _fechaLocal(sRows.first['abierta_en']);
    if (desde == null) return vacio;
    final limite = hasta ?? _fechaLocal(sRows.first['cerrada_en']) ?? DateTime.now();

    final cuentas = await _db.client
        .from('hosteleria_cuentas')
        .select('id, referencia, descripcion, creado_en')
        .eq('tipo', 'deuda')
        .or('descripcion.ilike.Consumo POS habitación %,referencia.like.POS-%') as List;

    final candidatos = <({int comandaId, DateTime creada})>[];
    final vistos = <int>{};
    for (final raw in cuentas) {
      final c = (raw as Map).cast<String, dynamic>();
      final creada = _fechaLocal(c['creado_en']);
      if (creada == null || creada.isBefore(desde) || !creada.isBefore(limite)) {
        continue;
      }
      final comandaId = _comandaIdDeCuenta(c);
      if (comandaId == null || !vistos.add(comandaId)) continue;
      candidatos.add((comandaId: comandaId, creada: creada));
    }
    if (candidatos.isEmpty) return vacio;

    candidatos.sort((a, b) => a.creada.compareTo(b.creada));
    final ids = [for (final c in candidatos) c.comandaId];

    final cRows = await _db.client
        .from('pos_comandas')
        .select('id, estado, items_json')
        .inFilter('id', ids) as List;
    final comandasPorId = <int, Map<String, dynamic>>{
      for (final r in cRows)
        if (r is Map && r['id'] != null)
          (r['id'] as num).toInt(): r.cast<String, dynamic>(),
    };

    final vRows = await _db.client
        .from('pos_ventas')
        .select('comanda_id, created_at')
        .inFilter('comanda_id', ids)
        .eq('estado', 'vigente') as List;
    final cobradasDespues = <int>{};
    for (final raw in vRows) {
      final v = (raw as Map).cast<String, dynamic>();
      final cid = (v['comanda_id'] as num?)?.toInt();
      if (cid == null) continue;
      final cand = candidatos.where((c) => c.comandaId == cid).firstOrNull;
      if (cand == null) continue;
      final creadaVenta = _fechaLocal(v['created_at']);
      // Una venta posterior a la carga al huésped (reapertura y cobro) ya la
      // contabiliza. Una anterior no debería existir, pero no la bloquea.
      if (creadaVenta == null || !creadaVenta.isBefore(cand.creada)) {
        cobradasDespues.add(cid);
      }
    }

    final items = <Map<String, dynamic>>[];
    var monto = 0.0;
    var comandas = 0;
    for (final cand in candidatos) {
      if (cobradasDespues.contains(cand.comandaId)) continue;
      final comanda = comandasPorId[cand.comandaId];
      if (comanda == null) continue;
      // Devuelta / reabierta: ya no está dejada como cuenta pendiente.
      if ((comanda['estado'] as String? ?? '') != 'cerrada') continue;
      final itemsComanda =
          _itemsSinCuentasPendientes(comanda['items_json'] as String?);
      if (itemsComanda.isEmpty) continue;
      comandas++;
      for (final item in itemsComanda) {
        final cant = (item['cantidad'] as num?)?.toDouble() ?? 1;
        final precio = (item['precio'] as num?)?.toDouble() ?? 0;
        monto += cant * precio;
        items.add(item);
      }
    }

    return (items: items, comandas: comandas, monto: monto);
  }

  /// Resumen de items consumidos en una sesión (para el reporte simple del cierre).
  ///
  /// Incluye tanto lo cobrado (`pos_ventas.items_json` vigente) como los
  /// consumos dejados como cuenta pendiente en la franja del turno (que ya
  /// descontaron inventario). Los ítems `tipo == 'cuenta_pendiente'` de una
  /// venta son cobro de deudas viejas ya contadas al dejarlas pendientes (o en
  /// su turno original) y no descuentan stock: no se suman otra vez.
  ///
  /// Los contornos se agrupan aparte como referencia informativa (su costo ya
  /// está incluido en el plato base).
  Future<
      ({
        List<Map<String, dynamic>> lineas,
        List<ResumenContorno> contornos,
        int cuentasPendientes,
        double montoCuentasPendientes,
      })> resumenItemsVentaDeSesion(int sesionId, {DateTime? hasta}) async {
    final ventas = await getVentasPorSesion(sesionId);
    final vigentes = ventas.where((v) => v.estado == 'vigente').toList();
    final pendientes =
        await _cuentasPendientesDelTurno(sesionId, hasta: hasta);

    final todosItems = <Map<String, dynamic>>[];
    for (final venta in vigentes) {
      todosItems.addAll(_itemsSinCuentasPendientes(venta.itemsJson));
    }
    todosItems.addAll(pendientes.items);

    final catCache = <String, String>{};

    Future<String> categoriaProducto(int? catId) async {
      final key = 'prod-$catId';
      if (catId == null) return 'Sin categoría';
      if (catCache.containsKey(key)) return catCache[key]!;
      final nombre = await _getCategoriaNombre(catId);
      catCache[key] = nombre;
      return nombre;
    }

    Future<String> categoriaPlato(int catId) async {
      final key = 'plato-$catId';
      if (!catCache.containsKey(key)) {
        final rows = await _db.client
            .from('platos_categorias')
            .select('nombre')
            .eq('id', catId)
            .limit(1);
        catCache[key] =
            rows.isNotEmpty ? rows.first['nombre'] as String : 'Sin categoría';
      }
      return catCache[key]!;
    }

    final acumulado = <String, Map<String, dynamic>>{};
    final contornosAcum = <String, Map<String, dynamic>>{};
    for (final item in todosItems) {
      final pid = (item['id'] as num?)?.toInt();
      if (pid == null) continue;
      final cant = (item['cantidad'] as num?)?.toDouble() ?? 1;
      final tipo = (item['tipo'] as String? ?? '').toLowerCase();
      final nombre = item['nombre'] as String? ?? 'Item #$pid';
      final precio = (item['precio'] as num?)?.toDouble() ?? 0;

      String categoria;
      if (tipo == 'producto') {
        final prod = await getProductoById(pid);
        categoria = await categoriaProducto(prod?.categoriaId);
      } else {
        final plato = await _getPlatoById(pid);
        categoria = plato != null
            ? await categoriaPlato(plato.categoriaId)
            : 'Sin categoría';
      }

      final key = '$tipo-$pid';
      final m = acumulado.putIfAbsent(
          key,
          () => {
                'producto_nombre': nombre,
                'cantidad': 0.0,
                'precio_venta': precio,
                'categoria': categoria,
              });
      m['cantidad'] = (m['cantidad'] as double) + cant;

      // Contornos servidos con el plato (informativo, agrupado por contorno)
      final contornos =
          (item['contornos'] as List?)?.cast<String>() ?? const [];
      final cantidades = (item['contorno_cantidades'] as List?) ?? const [];
      for (var i = 0; i < contornos.length; i++) {
        final cNombre = contornos[i];
        final porcion = i < cantidades.length
            ? ((cantidades[i] as num?)?.toDouble() ?? 1)
            : 1;
        final cm = contornosAcum.putIfAbsent(
            cNombre,
            () => {
                  'nombre': cNombre,
                  'cantidad': 0.0,
                });
        cm['cantidad'] = (cm['cantidad'] as double) + cant * porcion;
      }
    }

    final lineas = acumulado.values.toList()
      ..sort((a, b) => (a['producto_nombre'] as String)
          .compareTo(b['producto_nombre'] as String));
    final contornos = [
      for (final c in contornosAcum.values)
        ResumenContorno(
          nombre: c['nombre'] as String,
          cantidad: c['cantidad'] as double,
        ),
    ]..sort((a, b) => a.nombre.compareTo(b.nombre));
    return (
      lineas: lineas,
      contornos: contornos,
      cuentasPendientes: pendientes.comandas,
      montoCuentasPendientes: pendientes.monto,
    );
  }

  Future<PosPlato?> _getPlatoById(int platoId) async {
    final rows =
        await _db.client.from('platos').select().eq('id', platoId).limit(1);
    return rows.isEmpty ? null : PosPlato.fromMap(rows.first);
  }

  Future<String> _getCategoriaNombre(int? categoriaId) async {
    if (categoriaId == null) return 'Sin categoría';
    final rows = await _db.client
        .from('categorias')
        .select('nombre')
        .eq('id', categoriaId)
        .limit(1);
    return rows.isNotEmpty ? rows.first['nombre'] as String : 'Sin categoría';
  }

  /// Desglose por ingrediente para una sesión: total consumido, stock final, usos por plato.
  ///
  /// Usa la misma base de ítems que [resumenItemsVentaDeSesion] (ventas vigentes
  /// sin ítems `cuenta_pendiente` + consumos dejados como cuenta pendiente en
  /// el turno) para que el `total_consumido` cuadre con la bajada real de stock.
  Future<List<Map<String, dynamic>>> desgloseIngredientesDeSesion(
      int sesionId, {DateTime? hasta}) async {
    // 1. Obtener ítems consumidos en el turno (ventas vigentes + pendientes)
    final ventas = await getVentasPorSesion(sesionId);
    final ventasVigentes = ventas.where((v) => v.estado == 'vigente').toList();
    final pendientes =
        await _cuentasPendientesDelTurno(sesionId, hasta: hasta);

    final items = <Map<String, dynamic>>[];
    for (final venta in ventasVigentes) {
      items.addAll(_itemsSinCuentasPendientes(venta.itemsJson));
    }
    items.addAll(pendientes.items);
    if (items.isEmpty) return [];

    // 2. Acumular ingredientes a partir de los ítems consumidos
    final Map<int, Map<String, dynamic>> ingredientesAcum = {};

    void acumularIngrediente(
      int productoId,
      String nombre,
      double cantidad,
      String platoNombre,
    ) {
      final key = productoId;
      final m = ingredientesAcum.putIfAbsent(
          key,
          () => {
                'producto_id': productoId,
                'ingrediente': nombre,
                'total_consumido': 0.0,
                'usos': <Map<String, dynamic>>[],
              });
      m['total_consumido'] = (m['total_consumido'] as double) + cantidad;
      final usos = m['usos'] as List<Map<String, dynamic>>;
      usos.add({'plato': platoNombre, 'cantidad': cantidad});
    }

    for (final item in items) {
      final pid = (item['id'] as num?)?.toInt();
      final cant = (item['cantidad'] as num?)?.toDouble() ?? 1;
      if (pid == null) continue;

      final tipo = (item['tipo'] as String? ?? '').toLowerCase();

      if (tipo == 'producto') {
        // Producto para la venta: se descarga a sí mismo
        final prod = await getProductoById(pid);
        final prodNombre = prod?.nombre ?? 'Producto #$pid';
        acumularIngrediente(pid, prodNombre, cant, prodNombre);
      } else if (tipo == 'plato' || tipo == 'contorno') {
        // Plato o contorno compuesto: desglosar ingredientes de la tabla platos
        final ing = await getPlatoIngredientes(pid);
        // Para el nombre del plato, consultar tabla platos
        final platoRows = await _db.client
            .from('platos')
            .select('nombre')
            .eq('id', pid)
            .limit(1);
        final platoNombre = platoRows.isNotEmpty
            ? platoRows.first['nombre'] as String
            : 'Plato #$pid';
        for (final i in ing) {
          acumularIngrediente(
              i.productoId, i.nombre, i.cantidad * cant, platoNombre);
        }
      } else {
        // Fallback: intentar como plato si no es producto explícito
        final ing = await getPlatoIngredientes(pid);
        if (ing.isNotEmpty) {
          final platoRows = await _db.client
              .from('platos')
              .select('nombre')
              .eq('id', pid)
              .limit(1);
          final platoNombre = platoRows.isNotEmpty
              ? platoRows.first['nombre'] as String
              : 'Plato #$pid';
          for (final i in ing) {
            acumularIngrediente(
                i.productoId, i.nombre, i.cantidad * cant, platoNombre);
          }
        }
      }

      // Contornos
      final cids = <int>[
        ...?((item['contorno_ids'] as List?)
            ?.cast<num>()
            .map((n) => n.toInt())),
      ];
      final cantidades = (item['contorno_cantidades'] as List?) ?? const [];
      for (var i = 0; i < cids.length; i++) {
        final cid = cids[i];
        final porcion = i < cantidades.length
            ? ((cantidades[i] as num?)?.toDouble() ?? 1)
            : 1;
        final ing = await getPlatoIngredientes(cid);
        final contornoRows = await _db.client
            .from('platos')
            .select('nombre')
            .eq('id', cid)
            .limit(1);
        final contornoNombre = contornoRows.isNotEmpty
            ? contornoRows.first['nombre'] as String
            : 'Contorno #$cid';
        for (final i in ing) {
          acumularIngrediente(i.productoId, i.nombre,
              i.cantidad * cant * porcion, contornoNombre);
        }
      }
    }

    // 3. Obtener stock final de cada ingrediente (desde existencias)
    for (final entry in ingredientesAcum.entries) {
      final pid = entry.key;
      final m = entry.value;
      final exRows = await _db.client
          .from('existencias')
          .select('cantidad')
          .eq('producto_id', pid)
          .eq('almacen', 'restaurante')
          .limit(1);
      m['stock_final'] = exRows.isNotEmpty
          ? (exRows.first['cantidad'] as num?)?.toDouble() ?? 0
          : 0;
    }

    // 4. Convertir a lista ordenada
    final result = ingredientesAcum.values.toList();
    result.sort((a, b) =>
        (a['ingrediente'] as String).compareTo(b['ingrediente'] as String));
    return result;
  }
}
