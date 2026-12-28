import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/hostel_cuentas_repository.dart';

/// Tarjeta compacta con el estado de pago anticipado de una reserva
/// (`reservada`): muestra si está paga, cuánto lleva abonado, cuánto falta de
/// habitación y el saldo a favor disponible del titular, con botón para abonar.
class ReservaPagoResumenCard extends StatelessWidget {
  const ReservaPagoResumenCard({
    super.key,
    required this.info,
    required this.favorDisponible,
    required this.onCobrar,
    this.cargando = false,
  });

  final ReservaPagoInfo? info;
  final double favorDisponible;
  final VoidCallback? onCobrar;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final i = info;
    final pagada = i != null && i.pagada && i.pendiente <= 0.005;
    final verde = Colors.green.shade700;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: pagada
          ? Colors.green.withValues(alpha: 0.07)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: pagada
              ? Colors.green.withValues(alpha: 0.45)
              : scheme.outlineVariant,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  pagada ? Icons.check_circle : Icons.payments_outlined,
                  size: 19,
                  color: pagada ? verde : scheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Pago de la reserva',
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (pagada)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: Colors.green.withValues(alpha: 0.5)),
                    ),
                    child: Text(
                      'Reserva paga',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: verde,
                      ),
                    ),
                  )
                else if (cargando)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (i == null || (!i.tieneCargo && i.pagado <= 0.005))
              Text(
                'Sin pago anticipado: la habitación se cobrará al hacer check-in.',
                style:
                    TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
              )
            else ...[
              _fila('Ya pagado / abonado', formatoMoneda(i.pagado),
                  color: verde, negrita: true),
              const SizedBox(height: 4),
              _fila(
                'Pendiente de habitación',
                formatoMoneda(i.pendiente),
                color: i.pendiente > 0.005 ? scheme.error : verde,
                negrita: i.pendiente > 0.005,
              ),
            ],
            if (favorDisponible > 0.005) ...[
              const SizedBox(height: 4),
              _fila('Saldo a favor del cliente', formatoMoneda(favorDisponible),
                  color: verde),
            ],
            const SizedBox(height: 6),
            Text(
              pagada
                  ? 'Al hacer check-in solo se cobrará lo extra (por ejemplo '
                      'entrada anticipada o consumos); la habitación no se '
                      'cobra de nuevo.'
                  : 'El cliente puede cancelar la reserva ahora o dejar un '
                      'abono: al ingresar solo se cobra la diferencia.',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.paid_outlined, size: 18),
                label: Text(pagada ? 'Agregar abono' : 'Cobrar / abonar ahora'),
                onPressed: onCobrar,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fila(String label, String valor,
      {Color? color, bool negrita = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(fontSize: 13)),
        ),
        Text(
          valor,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: negrita ? FontWeight.w800 : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}
