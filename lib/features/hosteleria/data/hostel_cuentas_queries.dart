/// Lecturas del libro de cuentas de Hostelería y altas simples de asientos.
///
/// Cada movimiento es un asiento (`deuda` = debe, `favor` = haber) y el saldo
/// se recalcula siempre como `Σ(debe pendiente) − Σ(haber pendiente)`.
/// Las operaciones de pago viven en `hostel_cuentas_pagos.dart` y el cobro del
/// check-in en `hostel_cuentas_checkin.dart`.
library;

import 'cuenta_models.dart';
import 'hostel_db_backend.dart';

class HostelCuentasQueries {
  HostelCuentasQueries(this._db);

  final HostelDbBackend _db;

  static const String _selectCuenta = '''
    SELECT c.id, c.huesped_id, c.reserva_id, c.tipo, c.descripcion, c.monto,
           c.monto_original, c.monto_pendiente, c.pago_id, c.referencia,
           c.estado, c.creado_en, c.pagado_en,
           h.nombre AS huesped_nombre,
           COALESCE(h.numero_documento, h.cedula, '') AS huesped_documento
      FROM hosteleria_cuentas c
      JOIN hosteleria_huespedes h ON h.id = c.huesped_id
  ''';

  /// Historial de movimientos, opcionalmente filtrado por cliente o texto.
  Future<List<CuentaItem>> listar({
    int? huespedId,
    int? reservaId,
    String? q,
  }) async {
    final condiciones = <String>[];
    final params = <dynamic>[];
    if (huespedId != null) {
      params.add(huespedId);
      condiciones.add('c.huesped_id = \$${params.length}');
    }
    if (reservaId != null) {
      params.add(reservaId);
      condiciones.add('c.reserva_id = \$${params.length}');
    }
    final texto = q?.trim().toLowerCase() ?? '';
    if (texto.isNotEmpty) {
      condiciones.add(
        '(LOWER(h.nombre) LIKE \$${params.length + 1} '
        "OR LOWER(COALESCE(h.numero_documento, h.cedula, '')) "
        'LIKE \$${params.length + 1})',
      );
      params.add('%$texto%');
    }
    final where =
        condiciones.isEmpty ? '' : ' WHERE ${condiciones.join(' AND ')}';
    final rows = await _db.executeSql(
      '$_selectCuenta$where ORDER BY c.creado_en DESC, c.id DESC',
      params: params,
    );
    return rows.map(CuentaItem.fromMap).toList();
  }

  /// Resumen por cliente para la vista de cuentas.
  Future<List<CuentaResumen>> resumenes({String? q}) async {
    final items = await listar(q: q);
    final agrupados = <int, List<CuentaItem>>{};
    for (final item in items) {
      (agrupados[item.huespedId] ??= <CuentaItem>[]).add(item);
    }
    final resumenes = <CuentaResumen>[
      for (final entry in agrupados.entries)
        if (entry.value.isNotEmpty &&
            (entry.value.any((c) => c.debe > 0.005 ||
                c.haber > 0.005)))
          CuentaResumen.fromItems(entry.key, entry.value),
    ];
    // Primero los que tienen saldo a favor, luego los que tienen deuda.
    resumenes.sort((a, b) {
      final aFavor = a.favor;
      final bFavor = b.favor;
      if (aFavor > 0.005 && bFavor > 0.005) {
        return bFavor.compareTo(aFavor); // mayor favor primero
      }
      if (aFavor > 0.005) return -1; // a tiene favor, b no
      if (bFavor > 0.005) return 1; // b tiene favor, a no
      // Ninguno tiene favor: ordenar por deuda descendente
      return b.deuda.compareTo(a.deuda);
    });
    return resumenes;
  }

  Future<CuentaResumen> resumen(int huespedId) async =>
      CuentaResumen.fromItems(huespedId, await listar(huespedId: huespedId));

  /// Cuentas generadas dentro de una estancia, para el modal de habitación.
  Future<CuentaResumen> resumenPorReserva(int reservaId, int huespedId) async =>
      CuentaResumen.fromItems(
        huespedId,
        await listar(reservaId: reservaId),
      );

  /// Pendientes de estancias anteriores del mismo cliente.
  Future<List<CuentaItem>> pendientesPorHuesped(
    int huespedId, {
    int? excluirReservaId,
  }) async {
    final items = await listar(huespedId: huespedId);
    return items
        .where(
          (c) =>
              c.pendiente &&
              (excluirReservaId == null || c.reservaId != excluirReservaId),
        )
        .toList();
  }

  /// Pagos registrados con sus aplicaciones, para el historial narrado.
  Future<List<PagoItem>> historialPagos(int huespedId) async {
    try {
      return await _historialPagos(huespedId);
    } catch (_) {
      // BD de producción sin la migración aplicada todavía.
      return const [];
    }
  }

  /// Detalles del pago más reciente de [huespedId]: método de pago y notas
  /// narradas (referencia, teléfono, banco, etc.).
  ///
  /// Retorna `null` cuando no hay pagos registrados.
  Future<({String? metodo, String? notas})?> ultimoPago(int huespedId) async {
    try {
      final filas = await _db.executeSql(
        'SELECT metodo, notas FROM hosteleria_pagos WHERE huesped_id = \$1 '
        'ORDER BY creado_en DESC, id DESC LIMIT 1',
        params: [huespedId],
      );
      if (filas.isEmpty) return null;
      return (
        metodo: filas.first['metodo'] as String?,
        notas: filas.first['notas'] as String?,
      );
    } catch (_) {
      // BD de producción sin la migración aplicada todavía.
      return null;
    }
  }

  Future<List<PagoItem>> _historialPagos(int huespedId) async {
    final filas = await _db.executeSql(
      'SELECT id, huesped_id, reserva_id, metodo, monto, monto_efectivo, '
      'monto_favor, referencia, notas, creado_en '
      'FROM hosteleria_pagos WHERE huesped_id = \$1 '
      'ORDER BY creado_en DESC, id DESC',
      params: [huespedId],
    );
    final aplicaciones = await _db.executeSql(
      'SELECT a.pago_id, a.cuenta_id, a.monto, c.descripcion, c.tipo '
      'FROM hosteleria_pago_aplicaciones a '
      'JOIN hosteleria_cuentas c ON c.id = a.cuenta_id '
      'JOIN hosteleria_pagos p ON p.id = a.pago_id '
      'WHERE p.huesped_id = \$1 ORDER BY a.id',
      params: [huespedId],
    );
    final porPago = <int, List<AplicacionPago>>{};
    for (final a in aplicaciones) {
      (porPago[a['pago_id'] as int] ??= <AplicacionPago>[]).add(
        AplicacionPago(
          cuentaId: a['cuenta_id'] as int,
          descripcion: (a['descripcion'] as String?) ?? '',
          monto: (a['monto'] as num).toDouble(),
          tipo: (a['tipo'] as String?) ?? CuentaTipo.deuda,
        ),
      );
    }
    final generados = await _db.executeSql(
      'SELECT id, pago_id, descripcion, monto FROM hosteleria_cuentas '
      'WHERE pago_id IS NOT NULL AND tipo = \'favor\' AND huesped_id = \$1 '
      'ORDER BY id',
      params: [huespedId],
    );
    final generadosPorPago = <int, List<AplicacionPago>>{};
    for (final g in generados) {
      (generadosPorPago[g['pago_id'] as int] ??= <AplicacionPago>[]).add(
        AplicacionPago(
          cuentaId: g['id'] as int,
          descripcion: (g['descripcion'] as String?) ?? '',
          monto: (g['monto'] as num).toDouble(),
          tipo: CuentaTipo.favor,
        ),
      );
    }
    return [
      for (final fila in filas)
        PagoItem.fromMap(
          fila,
          porPago[fila['id'] as int] ?? const [],
          generadosPorPago[fila['id'] as int] ?? const [],
        ),
    ];
  }

  /// Montos pendientes de saldo a favor por reserva, para mostrar en la
  /// tarjeta de habitación de forma paralela a la deuda.
  Future<Map<int, double>> saldoAFavorPorReserva() async {
    final rows = await _db.executeSql(
      'SELECT reserva_id, SUM(COALESCE(monto_pendiente, monto)) AS total '
      'FROM hosteleria_cuentas '
      "WHERE reserva_id IS NOT NULL AND tipo = 'favor' "
      "AND estado = 'pendiente' "
      'GROUP BY reserva_id',
    );
    return {
      for (final r in rows)
        if (r['reserva_id'] is int &&
            ((r['total'] as num?)?.toDouble() ?? 0) > 0.005)
          r['reserva_id'] as int: (r['total'] as num).toDouble(),
    };
  }

  /// Montos pendientes de deuda por reserva, para pintar la casilla en amarillo.
  /// Los saldos a favor del cliente se administran en la cuenta única, no se
  /// descuentan aquí para no ocultar una deuda aún no aplicada.
  Future<Map<int, double>> deudaPendientePorReserva() async {
    final rows = await _db.executeSql(
      'SELECT reserva_id, SUM(COALESCE(monto_pendiente, monto)) AS total '
      'FROM hosteleria_cuentas '
      "WHERE reserva_id IS NOT NULL AND tipo = 'deuda' "
      "AND estado = 'pendiente' "
      'GROUP BY reserva_id',
    );
    return {
      for (final r in rows)
        if (r['reserva_id'] is int &&
            ((r['total'] as num?)?.toDouble() ?? 0) > 0.005)
          r['reserva_id'] as int: (r['total'] as num).toDouble(),
    };
  }

  /// Totales globales de deudas pendientes y saldos a favor disponibles.
  ///
  /// Se agrega en SQL y devuelve una sola fila para no traer todo el historial
  /// de asientos desde PostgreSQL en cada refresco del grid.
  Future<CuentasTotalesResumen> totalesPendientes() async {
    final rows = await _db.executeSql('''
      SELECT
        COUNT(CASE WHEN tipo = 'deuda' AND estado = 'pendiente'
                   AND COALESCE(monto_pendiente, monto) > 0.005
                   THEN 1 END) AS deuda_cantidad,
        COALESCE(SUM(CASE WHEN tipo = 'deuda' AND estado = 'pendiente'
                          AND COALESCE(monto_pendiente, monto) > 0.005
                          THEN COALESCE(monto_pendiente, monto) ELSE 0 END), 0)
          AS deuda_total,
        COUNT(DISTINCT CASE WHEN tipo = 'deuda' AND estado = 'pendiente'
                            AND COALESCE(monto_pendiente, monto) > 0.005
                            THEN huesped_id END) AS deuda_clientes,
        COUNT(CASE WHEN tipo = 'favor' AND estado = 'pendiente'
                   AND COALESCE(monto_pendiente, monto) > 0.005
                   THEN 1 END) AS favor_cantidad,
        COALESCE(SUM(CASE WHEN tipo = 'favor' AND estado = 'pendiente'
                          AND COALESCE(monto_pendiente, monto) > 0.005
                          THEN COALESCE(monto_pendiente, monto) ELSE 0 END), 0)
          AS favor_total,
        COUNT(DISTINCT CASE WHEN tipo = 'favor' AND estado = 'pendiente'
                            AND COALESCE(monto_pendiente, monto) > 0.005
                            THEN huesped_id END) AS favor_clientes
      FROM hosteleria_cuentas
    ''');
    int entero(dynamic v) =>
        v is num ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;
    double monto(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('${v ?? 0}') ?? 0;
    final r = rows.isEmpty ? const <String, dynamic>{} : rows.first;
    return CuentasTotalesResumen(
      deudaCantidad: entero(r['deuda_cantidad']),
      deudaTotal: monto(r['deuda_total']),
      deudaClientes: entero(r['deuda_clientes']),
      favorCantidad: entero(r['favor_cantidad']),
      favorTotal: monto(r['favor_total']),
      favorClientes: entero(r['favor_clientes']),
    );
  }

  /// Agrega una deuda o un saldo a favor escrito manualmente.
  Future<int> agregar({
    required int huespedId,
    required String tipo,
    required double monto,
    required String descripcion,
    int? reservaId,
  }) async {
    if (!CuentaTipo.opciones.contains(tipo)) {
      throw ArgumentError.value(tipo, 'tipo', 'Debe ser deuda o favor');
    }
    if (monto <= 0) {
      throw ArgumentError.value(monto, 'monto', 'Debe ser mayor que 0');
    }
    final desc = descripcion.trim();
    if (desc.isEmpty) {
      throw ArgumentError.value(
          descripcion, 'descripcion', 'No puede estar vacía');
    }
    return _db.insert('hosteleria_cuentas', {
      'huesped_id': huespedId,
      if (reservaId != null) 'reserva_id': reservaId,
      'tipo': tipo,
      'descripcion': desc,
      'monto': monto,
      'monto_original': monto,
      'monto_pendiente': monto,
      'estado': CuentaEstado.pendiente,
      'creado_en': DateTime.now().toIso8601String(),
    });
  }

  Future<void> marcarPagada(int cuentaId) async {
    await _db.updateById('hosteleria_cuentas', cuentaId, {
      'monto': 0.0,
      'monto_pendiente': 0.0,
      'estado': CuentaEstado.pagada,
      'pagado_en': DateTime.now().toIso8601String(),
    });
  }

  /// Elimina físicamente una cuenta agregada manualmente.
  /// Solo puede usarse si está pendiente y no tiene aplicaciones de pago.
  Future<void> eliminarCuentaManual(int cuentaId) async {
    final filas = await _db.executeSql(
      "SELECT id, estado, monto_pendiente FROM hosteleria_cuentas "
      "WHERE id = \$1 LIMIT 1",
      params: [cuentaId],
    );
    if (filas.isEmpty) return;
    final f = filas.first;
    final estado = f['estado'] as String? ?? '';
    final pendiente = (f['monto_pendiente'] as num?)?.toDouble() ?? 0;
    final apps = await _db.executeSql(
      'SELECT id FROM hosteleria_pago_aplicaciones WHERE cuenta_id = \$1 LIMIT 1',
      params: [cuentaId],
    );
    if (estado == CuentaEstado.pendiente && pendiente > 0.005 && apps.isEmpty) {
      await _db.deleteById('hosteleria_cuentas', cuentaId);
    }
  }

  /// Da de baja una cuenta generada por el sistema/POS.
  /// Solo puede usarse si está pendiente y no tiene aplicaciones de pago.
  /// No borra físicamente: marca como pagada (soft-delete) para preservar
  /// la trazabilidad contable.
  Future<void> darDeBajaCuentaSistema(int cuentaId) async {
    final filas = await _db.executeSql(
      "SELECT id, estado, monto_pendiente FROM hosteleria_cuentas "
      "WHERE id = \$1 LIMIT 1",
      params: [cuentaId],
    );
    if (filas.isEmpty) return;
    final f = filas.first;
    final estado = f['estado'] as String? ?? '';
    final pendiente = (f['monto_pendiente'] as num?)?.toDouble() ?? 0;
    final apps = await _db.executeSql(
      'SELECT id FROM hosteleria_pago_aplicaciones WHERE cuenta_id = \$1 LIMIT 1',
      params: [cuentaId],
    );
    if (estado == CuentaEstado.pendiente && pendiente > 0.005 && apps.isEmpty) {
      await _db.updateById('hosteleria_cuentas', cuentaId, {
        'monto': 0.0,
        'monto_pendiente': 0.0,
        'estado': CuentaEstado.pagada,
        'pagado_en': DateTime.now().toIso8601String(),
      });
    }
  }

  /// Deudas pendientes de todas las habitaciones de un grupo, con el nombre
  /// del huésped para poder cobrarlas juntas desde la vista de Grupos.
  Future<List<CuentaItem>> deudasPendientesGrupo(int grupoId) async {
    final rows = await _db.executeSql(
      '$_selectCuenta '
      'JOIN hosteleria_reservas r ON r.id = c.reserva_id '
      'WHERE r.grupo_id = \$1 '
      "AND r.estado IN ('reservada', 'ocupada') "
      "AND c.tipo = 'deuda' AND c.estado = 'pendiente' "
      'ORDER BY r.habitacion_id, c.creado_en, c.id',
      params: [grupoId],
    );
    return rows.map(CuentaItem.fromMap).toList();
  }
}
