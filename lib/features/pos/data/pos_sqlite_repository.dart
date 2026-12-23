/// Repositorio SQLite para el módulo POS (pruebas locales).
///
/// Implementa las operaciones críticas del POS usando [HostelDbBackend]
/// (que puede ser SQLite local o PostgreSQL vía [PostgresDbBackend]).
///
/// Permite usar el POS en modo pruebas sin tocar la base de datos real
/// de PostgreSQL.
library;

import 'dart:convert';

import '../../../features/hosteleria/data/hostel_db_backend.dart';
import '../../../features/hosteleria/data/hostel_postgres_backend.dart';
import '../../../features/hosteleria/data/hostel_sqlite_backend.dart';
import '../../../core/models/pos_models.dart';
import 'pos_venta_repository_base.dart';

/// Repositorio SQLite del POS con las operaciones esenciales para pruebas.
class PosSqliteRepository implements PosVentaRepositoryBase {
  PosSqliteRepository(this._db);

  final HostelDbBackend _db;

  // -------------------------------------------------------------------
  // Turnos de caja
  // -------------------------------------------------------------------

  /// Abre un turno de caja nuevo. Devuelve el ID de la sesión.
  @override
  Future<int> abrirTurno({
    required int usuarioId,
    double cajaInicial = 0,
  }) async {
    final ahora = DateTime.now().toIso8601String();
    final syncUuid = _generarUuid();
    return await _db.insert('pos_sesiones', {
      'usuario_id': usuarioId,
      'abierta_en': ahora,
      'caja_inicial': cajaInicial,
      'sync_uuid': syncUuid,
      'created_at': ahora,
      'updated_at': ahora,
    });
  }

  /// Obtiene el turno abierto actual (o null si no hay ninguno).
  @override
  Future<PosSesion?> getTurnoAbierto() async {
    final filas = await _db.executeSql(
      'SELECT * FROM pos_sesiones WHERE cerrada_en IS NULL ORDER BY abierta_en DESC LIMIT 1',
      params: [],
    );
    if (filas.isEmpty) return null;
    return PosSesion.fromMap(filas.first);
  }

  /// Verifica si hay un turno abierto.
  @override
  Future<bool> sesionAbierta() async {
    final filas = await _db.executeSql(
      'SELECT COUNT(*) AS cnt FROM pos_sesiones WHERE cerrada_en IS NULL',
      params: [],
    );
    return filas.isNotEmpty && (filas.first['cnt'] as int? ?? 0) > 0;
  }

  // -------------------------------------------------------------------
  // Mesas y habitaciones
  // -------------------------------------------------------------------

  /// Lista todas las mesas activas.
  @override
  Future<List<PosMesa>> getMesas({bool soloActivos = true}) async {
    final sql = soloActivos
        ? 'SELECT * FROM pos_mesas WHERE activo = 1 ORDER BY numero'
        : 'SELECT * FROM pos_mesas ORDER BY numero';
    final filas = await _db.executeSql(sql, params: []);
    return filas.map((f) => PosMesa.fromMap(f)).toList();
  }

  /// Lista todas las habitaciones activas.
  @override
  Future<List<Habitacion>> getHabitaciones({bool soloActivas = true}) async {
    final sql = '''
      SELECT h.id, h.numero, h.piso, h.tipo, h.tipo_id, h.activo, h.creado_en,
             h.updated_at, h.estado, h.estado_notas,
             COALESCE(t.nombre, h.tipo) AS tipo_display,
             t.capacidad AS capacidad, t.costo AS costo
      FROM habitaciones h
      LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id
      ${soloActivas ? 'WHERE h.activo = 1' : ''}
      ORDER BY h.numero
    ''';
    final filas = await _db.executeSql(sql, params: []);
    return filas.map((f) => Habitacion.fromMap(f)).toList();
  }

  // -------------------------------------------------------------------
  // Comandas
  // -------------------------------------------------------------------

  /// Guarda (crea o actualiza) una comanda abierta. Devuelve el ID.
  @override
  Future<int> guardarComanda({
    required int sesionId,
    required List<Map<String, dynamic>> items,
    required double total,
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    String? habitaciones,
  }) async {
    final ahora = DateTime.now().toIso8601String();
    final itemsJson = _encodeItems(items);

    // Verificar si ya existe una comanda abierta para esta mesa/habitación
    final existente = await _buscarComandaAbierta(
      mesaId: mesaId,
      habitacionId: habitacionId,
    );
    if (existente != null) {
      await _db.updateById('pos_comandas', existente.id, {
        'items_json': itemsJson,
        'total': total,
        'updated_at': ahora,
        if (habitaciones != null) 'habitaciones': habitaciones,
      });
      return existente.id;
    }

    return await _db.insert('pos_comandas', {
      'sesion_id': sesionId,
      'usuario_id': usuarioId,
      'mesa_id': mesaId,
      'habitacion_id': habitacionId,
      'habitaciones': habitaciones,
      'estado': 'abierta',
      'total': total,
      'items_json': itemsJson,
      'created_at': ahora,
      'updated_at': ahora,
    });
  }

  /// Obtiene la comanda abierta de una mesa o habitación (la más reciente).
  @override
  Future<PosComanda?> getComandaAbierta({
    int? mesaId,
    int? habitacionId,
  }) async {
    return _buscarComandaAbierta(mesaId: mesaId, habitacionId: habitacionId);
  }

  Future<PosComanda?> _buscarComandaAbierta({
    int? mesaId,
    int? habitacionId,
  }) async {
    if (mesaId != null) {
      final filas = await _db.executeSql(
        'SELECT * FROM pos_comandas WHERE mesa_id = ? AND estado = ? ORDER BY id DESC LIMIT 1',
        params: [mesaId, 'abierta'],
      );
      if (filas.isNotEmpty) return PosComanda.fromMap(filas.first);
      return null;
    }
    if (habitacionId != null) {
      final filas = await _db.executeSql(
        'SELECT * FROM pos_comandas WHERE habitacion_id = ? AND estado = ? ORDER BY id DESC LIMIT 1',
        params: [habitacionId, 'abierta'],
      );
      if (filas.isNotEmpty) return PosComanda.fromMap(filas.first);
      return null;
    }
    return null;
  }

  /// Cierra una comanda (cambia estado a 'cerrada').
  @override
  Future<void> cerrarComanda(int comandaId) async {
    final ahora = DateTime.now().toIso8601String();
    await _db.updateById('pos_comandas', comandaId, {
      'estado': 'cerrada',
      'updated_at': ahora,
    });
  }

  /// Reabre una comanda cerrada (cambia estado a 'abierta').
  @override
  Future<void> reabrirComanda(int comandaId) async {
    final ahora = DateTime.now().toIso8601String();
    await _db.updateById('pos_comandas', comandaId, {
      'estado': 'abierta',
      'updated_at': ahora,
    });
  }

  /// Elimina una comanda.
  @override
  Future<void> eliminarComanda(int comandaId) async {
    await _db.deleteById('pos_comandas', comandaId);
  }

  /// Lista todas las comandas abiertas.
  @override
  Future<List<PosComanda>> getComandasAbiertas() async {
    final filas = await _db.executeSql(
      'SELECT * FROM pos_comandas WHERE estado = ? ORDER BY updated_at DESC',
      params: ['abierta'],
    );
    return filas.map((f) => PosComanda.fromMap(f)).toList();
  }

  // -------------------------------------------------------------------
  // Ventas
  // -------------------------------------------------------------------

  /// Obtiene el siguiente correlativo para una venta.
  @override
  Future<int> siguienteCorrelativo() async {
    final filas = await _db.executeSql(
      'SELECT MAX(correlativo) AS max FROM pos_ventas',
      params: [],
    );
    final max = filas.isNotEmpty ? (filas.first['max'] as int? ?? 0) : 0;
    return max + 1;
  }

  /// Registra una venta vigente. Devuelve el ID de la venta.
  @override
  Future<int> registrarVenta({
    required int correlativo,
    required double total,
    required List<Map<String, dynamic>> items,
    int? comandaId,
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    int? sesionId,
    double? tasaBs,
  }) async {
    final ahora = DateTime.now().toIso8601String();
    final syncUuid = _generarUuid();
    final itemsJson = _encodeItems(items);

    return await _db.insert('pos_ventas', {
      'comanda_id': comandaId,
      'correlativo': correlativo,
      'total': total,
      'items_json': itemsJson,
      'mesa_id': mesaId,
      'habitacion_id': habitacionId,
      'usuario_id': usuarioId,
      'sesion_id': sesionId,
      'estado': 'vigente',
      'tasa_bs': tasaBs,
      'sync_uuid': syncUuid,
      'created_at': ahora,
      'updated_at': ahora,
    });
  }

  /// Aplica movimientos de inventario para una venta.
  @override
  Future<void> aplicarMovimientosVenta({
    required int ventaId,
    required List<Map<String, dynamic>> movimientos,
    String? registradoPor,
  }) async {
    final ahora = DateTime.now().toIso8601String();
    for (final mov in movimientos) {
      final productoId = mov['producto_id'] as int;
      final cantidad = (mov['cantidad'] as num? ?? 0).toDouble();
      final almacen = (mov['almacen'] as String?) ?? 'principal';

      // Obtener existencia actual
      final exRows = await _db.executeSql(
        'SELECT id, cantidad FROM existencias WHERE producto_id = ? AND almacen = ? LIMIT 1',
        params: [productoId, almacen],
      );

      final cantAnterior = exRows.isNotEmpty
          ? (exRows.first['cantidad'] as num? ?? 0).toDouble()
          : 0.0;
      final cantNueva = cantAnterior - cantidad;

      // Registrar movimiento
      await _db.insert('movimientos', {
        'producto_id': productoId,
        'venta_id': ventaId,
        'tipo': 'venta',
        'cantidad': cantidad,
        'cantidad_anterior': cantAnterior,
        'cantidad_nueva': cantNueva,
        'observaciones': 'Venta #$ventaId',
        'almacen': almacen,
        'registrado_por': registradoPor,
        'fecha_movimiento': ahora,
        'created_at': ahora,
      });

      // Actualizar existencia
      if (exRows.isNotEmpty) {
        await _db.updateById('existencias', exRows.first['id'] as int, {
          'cantidad': cantNueva,
          'updated_at': ahora,
        });
      } else {
        await _db.insert('existencias', {
          'producto_id': productoId,
          'almacen': almacen,
          'cantidad': cantNueva,
          'created_at': ahora,
          'updated_at': ahora,
        });
      }
    }
  }

  // -------------------------------------------------------------------
  // Utilidades privadas
  // -------------------------------------------------------------------

  String _generarUuid() {
    return 'uuid-${DateTime.now().millisecondsSinceEpoch}';
  }

  String _encodeItems(List<Map<String, dynamic>> items) {
    return const JsonEncoder().convert(items);
  }

  /// Devuelve true si el módulo está usando SQLite local.
  bool get modoPruebas => _db is SqliteDbBackend;
}
