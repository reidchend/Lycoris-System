/// Estado de pago de una reserva antes de hacer check-in ("reserva paga").
///
/// Se apoya en los asientos reales del ledger (`hosteleria_cuentas` de tipo
/// `deuda` con descripción `'Habitación %'`) y en lo aplicado por los pagos
/// (`hosteleria_pago_aplicaciones`). Ignora cargos manuales, POS o traslados
/// (`Pendiente de ...`) para que el indicador refleje únicamente si la
/// habitación de esa reserva ya está cancelada.
library;

import 'hostel_db_backend.dart';

class ReservaPagoInfo {
  const ReservaPagoInfo({
    required this.pagado,
    required this.pendiente,
    required this.pagada,
    this.tieneCargo = false,
  });

  static const ReservaPagoInfo vacio =
      ReservaPagoInfo(pagado: 0, pendiente: 0, pagada: false);

  /// Total aplicado a los cargos de habitación de la reserva (incluye pagos
  /// en efectivo/bolívares y saldo a favor consumido).
  final double pagado;

  /// Saldo pendiente de los cargos de habitación de la reserva.
  final double pendiente;

  /// `true` cuando la reserva tiene cargo de habitación con importe mayor a 0
  /// y ya no le queda saldo pendiente.
  final bool pagada;

  /// Si existe asiento de habitación creado (por anticipo o por check-in).
  final bool tieneCargo;

  bool get tieneAbono => pagado > 0.005;

  factory ReservaPagoInfo.fromRow(Map<String, dynamic> row) {
    final pagado = (row['aplicado'] as num?)?.toDouble() ?? 0.0;
    final pendiente = (row['pendiente'] as num?)?.toDouble() ?? 0.0;
    final original = (row['original'] as num?)?.toDouble() ?? 0.0;
    return ReservaPagoInfo(
      pagado: pagado,
      pendiente: pendiente < 0 ? 0.0 : pendiente,
      pagada: original > 0.005 && pendiente <= 0.005,
      tieneCargo: true,
    );
  }
}

class HostelCuentasReserva {
  HostelCuentasReserva(this._db);

  final HostelDbBackend _db;

  static const String _selectBase = '''
    SELECT c.reserva_id,
           COALESCE(SUM(COALESCE(c.monto_original, c.monto)), 0) AS original,
           COALESCE(SUM(CASE WHEN c.estado = 'pendiente'
                             THEN COALESCE(c.monto_pendiente, c.monto)
                             ELSE 0 END), 0) AS pendiente,
           COALESCE((
             SELECT SUM(a.monto)
             FROM hosteleria_pago_aplicaciones a
             JOIN hosteleria_cuentas c2 ON c2.id = a.cuenta_id
             WHERE c2.reserva_id = c.reserva_id
               AND c2.tipo = 'deuda'
               AND c2.descripcion LIKE 'Habitación %'
           ), 0) AS aplicado
      FROM hosteleria_cuentas c
     WHERE c.reserva_id IS NOT NULL
       AND c.tipo = 'deuda'
       AND c.descripcion LIKE 'Habitación %'
  ''';

  /// Mapa `reservaId -> ReservaPagoInfo` para todas las reservas que ya tienen
  /// asiento de habitación (las que no tienen cargo devuelven [ReservaPagoInfo.vacio]
  /// al consultarlas individualmente).
  Future<Map<int, ReservaPagoInfo>> estadoPagoReservas() async {
    final rows = await _db.executeSql('$_selectBase GROUP BY c.reserva_id');
    return {
      for (final r in rows)
        if (r['reserva_id'] is int)
          r['reserva_id'] as int: ReservaPagoInfo.fromRow(r),
    };
  }

  Future<ReservaPagoInfo> infoPagoReserva(int reservaId) async {
    final rows = await _db.executeSql(
      '$_selectBase AND c.reserva_id = \$1 GROUP BY c.reserva_id',
      params: [reservaId],
    );
    if (rows.isEmpty) return ReservaPagoInfo.vacio;
    return ReservaPagoInfo.fromRow(rows.first);
  }
}
