/// Cargo de habitación y aplicación del pago al hacer check-in.
///
/// Registra en la cuenta el cargo de la habitación y, si hubo cobro en el
/// check-in, el pago recibido. Es idempotente por reserva: repetir el
/// check-in no duplica movimientos.
library;

import '../../../core/models/hosteleria_models.dart';
import 'cuenta_models.dart';
import 'hostel_cuentas_pagos.dart';
import 'hostel_db_backend.dart';
import 'metodo_pago_models.dart';

class HostelCuentasCheckin {
  HostelCuentasCheckin(this._pagos);

  final HostelCuentasPagos _pagos;

  /// Registra en la cuenta el cargo de la habitación y, si hubo cobro en el
  /// check-in, el pago recibido.
  ///
  /// - Sin pago (Finalizar en el paso 1): deuda completa pendiente, marcada
  ///   como "Pendiente por cancelar".
  /// - Pago exacto: deuda + pago del mismo monto => saldo 0.
  /// - Pago menor: deuda + pago parcial => diferencia como deuda.
  /// - Pago mayor: deuda + pago mayor => sobrante como saldo a favor.
  /// - Si la reserva ya tenía un cargo de habitación por un anticipo ("dejar
  ///   reserva paga"), se concilia contra lo ya aplicado en lugar de duplicarlo.
  ///
  /// Se llama dentro de la transacción que ocupa la reserva.
  Future<void> registrarCobroCheckIn({
    required HostelDbBackend tx,
    required int reservaId,
    required int huespedId,
    required int habitacionId,
    required ModalidadEstancia modalidad,
    int? bloqueHoras,
    int noches = 1,
    double cargoAnticipada = 0,
    double cargoColchon = 0,
    PagoCheckin? pago,
  }) async {
    final filas = await tx.executeSql(
      'SELECT h.numero, COALESCE(t.costo, 0) AS costo, COALESCE(t.costo_horas, 0) AS costo_horas '
      'FROM habitaciones h '
      'LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id '
      'WHERE h.id = \$1 LIMIT 1',
      params: [habitacionId],
    );
    if (filas.isEmpty) return;
    // Los saldos de estancias anteriores se reflejan en la estancia actual.
    await _trasladarPendientes(
      tx,
      reservaId: reservaId,
      huespedId: huespedId,
      pago: pago,
    );
    final costoNoche = (filas.first['costo'] as num?)?.toDouble() ?? 0;
    final costoHoras = (filas.first['costo_horas'] as num?)?.toDouble() ?? 0;
    final numero = filas.first['numero'] ?? '';
    final esHoras = modalidad == ModalidadEstancia.horas;
    final nochesCobradas = esHoras ? 1 : (noches < 1 ? 1 : noches);
    // Noche: costo por noche * noches + colchón. OP: tarifa fija por bloque OP + colchón.
    final costoUnitario = esHoras ? costoHoras : costoNoche;
    final costo = costoUnitario * (esHoras ? 1 : nochesCobradas) + cargoColchon;
    final detalle = esHoras
        ? 'OP ${bloqueHoras ?? 3} h'
        : nochesCobradas > 1
            ? '$nochesCobradas noches'
            : 'Noche';
    final base = 'Habitación $numero · $detalle';
    final ahora = DateTime.now().toIso8601String();

    final deudaExistente = await tx.executeSql(
      'SELECT id, pagado_en FROM hosteleria_cuentas '
      "WHERE reserva_id = \$1 AND tipo = 'deuda' "
      "AND descripcion LIKE 'Habitación %' ORDER BY id LIMIT 1",
      params: [reservaId],
    );
    int? idDeudaHabitacion;
    if (deudaExistente.isNotEmpty) {
      final id = deudaExistente.first['id'] as int;
      idDeudaHabitacion = id;
      final aplicado = await _aplicadoEnCuenta(tx, id);
      var restante = costo - aplicado;
      if (restante < 0) restante = 0.0;
      final pagada = restante <= 0.005;
      await tx.updateById('hosteleria_cuentas', id, {
        'descripcion':
            (pagada || pago != null) ? base : '$base · Pendiente por cancelar',
        'monto': restante,
        'monto_original': costo,
        'monto_pendiente': restante,
        'estado': pagada ? CuentaEstado.pagada : CuentaEstado.pendiente,
        'pagado_en':
            pagada ? (deudaExistente.first['pagado_en'] ?? ahora) : null,
      });
      // Si bajó el costo (por ejemplo quitaron el colchón) y el anticipo ya
      // cubría de más, el sobrante queda visible como saldo a favor del cliente.
      await _conciliarExcesoAnticipo(
        tx,
        reservaId: reservaId,
        huespedId: huespedId,
        cuentaId: id,
        exceso: aplicado - costo,
        numero: '$numero',
        ahora: ahora,
      );
    } else if (costo > 0) {
      idDeudaHabitacion = await tx.insert('hosteleria_cuentas', {
        'huesped_id': huespedId,
        'reserva_id': reservaId,
        'tipo': CuentaTipo.deuda,
        'descripcion': pago == null ? '$base · Pendiente por cancelar' : base,
        'monto': costo,
        'monto_original': costo,
        'monto_pendiente': costo,
        'estado': CuentaEstado.pendiente,
        'creado_en': ahora,
      });
    }

    // La entrada anticipada se cobra una sola vez al ingresar, como asiento
    // independiente para que los reportes de ingresos puedan conciliarla.
    int? idDeudaAnticipada;
    final baseAnticipada = 'Entrada anticipada Habitación $numero';
    final anticipadaExistente = await tx.executeSql(
      'SELECT id, pagado_en FROM hosteleria_cuentas '
      "WHERE reserva_id = \$1 AND tipo = 'deuda' "
      "AND descripcion LIKE 'Entrada anticipada %' ORDER BY id LIMIT 1",
      params: [reservaId],
    );
    if (cargoAnticipada > 0.005) {
      int? idAnt;
      var aplicadoAnt = 0.0;
      if (anticipadaExistente.isNotEmpty) {
        idAnt = anticipadaExistente.first['id'] as int;
        aplicadoAnt = await _aplicadoEnCuenta(tx, idAnt);
      }
      var restanteAnt = cargoAnticipada - aplicadoAnt;
      if (restanteAnt < 0) restanteAnt = 0.0;
      final pagadaAnt = restanteAnt <= 0.005;
      final descAnt = (pagadaAnt || pago != null)
          ? baseAnticipada
          : '$baseAnticipada · Pendiente por cancelar';
      if (idAnt != null) {
        idDeudaAnticipada = idAnt;
        await tx.updateById('hosteleria_cuentas', idAnt, {
          'descripcion': descAnt,
          'monto': restanteAnt,
          'monto_original': cargoAnticipada,
          'monto_pendiente': restanteAnt,
          'estado': pagadaAnt ? CuentaEstado.pagada : CuentaEstado.pendiente,
          'pagado_en': pagadaAnt
              ? (anticipadaExistente.first['pagado_en'] ?? ahora)
              : null,
        });
      } else {
        idDeudaAnticipada = await tx.insert('hosteleria_cuentas', {
          'huesped_id': huespedId,
          'reserva_id': reservaId,
          'tipo': CuentaTipo.deuda,
          'descripcion': descAnt,
          'monto': restanteAnt,
          'monto_original': cargoAnticipada,
          'monto_pendiente': restanteAnt,
          'estado': pagadaAnt ? CuentaEstado.pagada : CuentaEstado.pendiente,
          'creado_en': ahora,
          if (pagadaAnt) 'pagado_en': ahora,
        });
      }
    } else if (anticipadaExistente.isNotEmpty) {
      final idAnt = anticipadaExistente.first['id'] as int;
      final aplicadoAnt = await _aplicadoEnCuenta(tx, idAnt);
      if (aplicadoAnt <= 0.005) {
        await tx.deleteById('hosteleria_cuentas', idAnt);
      } else {
        await tx.updateById('hosteleria_cuentas', idAnt, {
          'descripcion': baseAnticipada,
          'monto': 0.0,
          'monto_original': aplicadoAnt,
          'monto_pendiente': 0.0,
          'estado': CuentaEstado.pagada,
          'pagado_en': anticipadaExistente.first['pagado_en'] ?? ahora,
        });
      }
    }

    final cobro = pago;
    if (cobro == null || !cobro.tienePago) return;

    // Idempotencia: un segundo check-in de la misma reserva no cobra dos veces.
    // Los anticipos de la reserva NO bloquean el cobro de la diferencia al
    // ingresar: solo bloquean los pagos hechos durante un check-in previo.
    final pagosCheckinPrevios = await tx.executeSql(
      'SELECT id FROM hosteleria_pagos '
      'WHERE reserva_id = \$1 '
      "AND (notas IS NULL OR notas NOT LIKE '$patronNotasAnticipoReserva') "
      'LIMIT 1',
      params: [reservaId],
    );
    if (pagosCheckinPrevios.isNotEmpty) return;

    // Legacy: `pagarDeudasAnteriores` sin IDs significa "todas las pendientes".
    final todas = cobro.cuentaIds == null && cobro.pagarDeudasAnteriores;
    final ids = <int>{
      if (cobro.cuentaIds != null) ...cobro.cuentaIds!,
      if (idDeudaHabitacion != null) idDeudaHabitacion,
      if (idDeudaAnticipada != null) idDeudaAnticipada,
    };
    // Si la reserva ya quedó saldada con anticipos no se llama a `registrarPago`:
    // sin deuda pendiente convertiría el monto sugerido en un saldo a favor
    // fantasma (el dinero ya está en caja desde el anticipo).
    final paramsPend = <dynamic>[huespedId];
    var filtroIds = '';
    if (!todas) {
      if (ids.isEmpty) return;
      filtroIds =
          ' AND id IN (${List.generate(ids.length, (i) => '\$${i + 2}').join(', ')})';
      paramsPend.addAll(ids);
    }
    final pendientes = await tx.executeSql(
      'SELECT COALESCE(SUM(COALESCE(monto_pendiente, monto)), 0) AS total '
      "FROM hosteleria_cuentas WHERE tipo = 'deuda' AND estado = 'pendiente' "
      'AND huesped_id = \$1$filtroIds',
      params: paramsPend,
    );
    final pendienteTotal =
        (pendientes.first['total'] as num?)?.toDouble() ?? 0.0;
    if (pendienteTotal <= 0.005) return;

    await _pagos.registrarPago(
      txExistente: tx,
      pago: cobro,
      cuentaIds: todas || ids.isEmpty ? null : ids.toList(),
      huespedId: huespedId,
      reservaId: reservaId,
    );
  }

  Future<double> _aplicadoEnCuenta(HostelDbBackend tx, int cuentaId) async {
    final rows = await tx.executeSql(
      'SELECT COALESCE(SUM(monto), 0) AS aplicado '
      'FROM hosteleria_pago_aplicaciones WHERE cuenta_id = \$1',
      params: [cuentaId],
    );
    return (rows.first['aplicado'] as num?)?.toDouble() ?? 0.0;
  }

  Future<void> _conciliarExcesoAnticipo(
    HostelDbBackend tx, {
    required int reservaId,
    required int huespedId,
    required int cuentaId,
    required double exceso,
    required String numero,
    required String ahora,
  }) async {
    final refAjuste = 'AJUSTE-CARGO-$cuentaId';
    final existentes = await tx.executeSql(
      "SELECT id FROM hosteleria_cuentas WHERE tipo = 'favor' "
      'AND referencia = \$1 LIMIT 1',
      params: [refAjuste],
    );
    if (existentes.isNotEmpty) {
      final id = existentes.first['id'] as int;
      final usos = await tx.executeSql(
        'SELECT COALESCE(SUM(monto), 0) AS usado '
        'FROM hosteleria_pago_aplicaciones WHERE cuenta_id = \$1',
        params: [id],
      );
      final usado = (usos.first['usado'] as num?)?.toDouble() ?? 0.0;
      var restante = exceso - usado;
      if (restante < 0 || exceso <= 0.005) restante = 0.0;
      final pagada = restante <= 0.005;
      await tx.updateById('hosteleria_cuentas', id, {
        'monto': restante,
        'monto_pendiente': restante,
        'monto_original': exceso < 0 ? 0.0 : exceso,
        'estado': pagada ? CuentaEstado.pagada : CuentaEstado.pendiente,
        'pagado_en': pagada ? ahora : null,
      });
      return;
    }
    if (exceso <= 0.005) return;
    await tx.insert('hosteleria_cuentas', {
      'huesped_id': huespedId,
      'reserva_id': reservaId,
      'tipo': CuentaTipo.favor,
      'descripcion': 'Saldo a favor · Ajuste de cargo Habitación $numero',
      'monto': exceso,
      'monto_original': exceso,
      'monto_pendiente': exceso,
      'referencia': refAjuste,
      'estado': CuentaEstado.pendiente,
      'creado_en': ahora,
    });
  }

  /// Compatibilidad con llamadas anteriores: cargo sin pago.
  Future<void> cobrarCheckIn({
    required HostelDbBackend tx,
    required int reservaId,
    required int huespedId,
    required int habitacionId,
    required ModalidadEstancia modalidad,
    int? bloqueHoras,
  }) =>
      registrarCobroCheckIn(
        tx: tx,
        reservaId: reservaId,
        huespedId: huespedId,
        habitacionId: habitacionId,
        modalidad: modalidad,
        bloqueHoras: bloqueHoras,
      );

  /// Inserta un movimiento una sola vez por reserva/tipo/descripción.
  Future<void> _insertarUnico(
    HostelDbBackend tx, {
    int? reservaId,
    required int huespedId,
    required String tipo,
    required String descripcion,
    required double monto,
    String estado = CuentaEstado.pendiente,
  }) async {
    final condiciones = <String>[];
    final params = <dynamic>[];
    if (reservaId == null) {
      condiciones.add('reserva_id IS NULL');
    } else {
      params.add(reservaId);
      condiciones.add('reserva_id = \$${params.length}');
    }
    params.add(tipo);
    condiciones.add('tipo = \$${params.length}');
    params.add(descripcion);
    condiciones.add('descripcion = \$${params.length}');
    final existe = await tx.executeSql(
      'SELECT id FROM hosteleria_cuentas '
      'WHERE ${condiciones.join(' AND ')} LIMIT 1',
      params: params,
    );
    if (existe.isNotEmpty) return;
    await tx.insert('hosteleria_cuentas', {
      'huesped_id': huespedId,
      if (reservaId != null) 'reserva_id': reservaId,
      'tipo': tipo,
      'descripcion': descripcion,
      'monto': monto,
      'monto_original': monto,
      'monto_pendiente': estado == CuentaEstado.pendiente ? monto : 0.0,
      'estado': estado,
      'creado_en': DateTime.now().toIso8601String(),
      if (estado == CuentaEstado.pagada)
        'pagado_en': DateTime.now().toIso8601String(),
    });
  }

  /// Traslada los pendientes de estancias anteriores a la estancia actual.
  ///
  /// Solo crea copias visibles para deudas que quedan pendientes en la nueva
  /// estancia. Las deudas que se pagan en este check-in y los saldos a favor
  /// que se usan se dejan como asientos originales para que el pago los
  /// vincule directamente y no genere chips duplicados sin desglose.
  Future<void> _trasladarPendientes(
    HostelDbBackend tx, {
    required int reservaId,
    required int huespedId,
    PagoCheckin? pago,
  }) async {
    // No se trasladan deudas de otras reservas que siguen siendo futuras
    // (`estado = 'reservada'`): esas deudas pertenecen a esa reserva y podrían
    // ya estar siendo abonadas como anticipo. Sí se trasladan las de estancias
    // anteriores y las cargadas sin reserva (`reserva_id IS NULL`).
    final filas = await tx.executeSql(
      'SELECT id, reserva_id, tipo, descripcion, monto, monto_pendiente, creado_en '
      'FROM hosteleria_cuentas '
      'WHERE huesped_id = \$1 AND estado = \'pendiente\' '
      'AND (reserva_id IS NULL OR reserva_id != \$2) '
      'AND (reserva_id IS NULL OR reserva_id NOT IN '
      '  (SELECT id FROM hosteleria_reservas WHERE estado = \'reservada\')) '
      'ORDER BY creado_en, id',
      params: [huespedId, reservaId],
    );
    for (final fila in filas) {
      final item = CuentaItem.fromMap({
        'id': fila['id'],
        'huesped_id': huespedId,
        'reserva_id': fila['reserva_id'],
        'tipo': fila['tipo'],
        'descripcion': fila['descripcion'],
        'monto': fila['monto'],
        'monto_pendiente': fila['monto_pendiente'],
        'estado': CuentaEstado.pendiente,
        'creado_en': fila['creado_en'],
      });
      final monto = item.saldoPendiente;
      if (monto <= 0) continue;
      final sello = '${item.etiquetaOrigen} (cuenta #${item.id})';

      if (item.esFavor) {
        // Los saldos a favor se aplican sobre los originales; no se duplica.
        continue;
      } else {
        final sePagaAqui = pago?.cuentaIds?.contains(item.id) ??
            pago?.pagarDeudasAnteriores ??
            false;
        if (sePagaAqui) {
          // El pago se aplica a la deuda original; evitar copia pagada huérfana.
          continue;
        }
        await _insertarUnico(
          tx,
          reservaId: reservaId,
          huespedId: huespedId,
          tipo: CuentaTipo.deuda,
          descripcion: 'Pendiente de $sello · ${item.descripcion}',
          monto: monto,
          estado: CuentaEstado.pendiente,
        );
        await tx.updateById('hosteleria_cuentas', item.id, {
          'monto': 0.0,
          'monto_pendiente': 0.0,
          'estado': CuentaEstado.pagada,
          'pagado_en': DateTime.now().toIso8601String(),
          'referencia': 'TRASLADADO-A-RESERVA-$reservaId',
        });
      }
    }
  }
}
