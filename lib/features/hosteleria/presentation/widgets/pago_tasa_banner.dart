import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';

/// Aviso con la tasa vigente (o su ausencia) y acceso rápido para editarla.
///
/// Diseñado para que la tasa destaque y el usuario no pueda pasarla por alto
/// cuando haya métodos en bolívares.
class PagoTasaBanner extends StatelessWidget {
  const PagoTasaBanner({
    super.key,
    required this.tasa,
    required this.tasaActualizadaEn,
    this.onEditarTasa,
  });

  /// Tasa Bs por dólar (0 si todavía no se configuró).
  final double tasa;
  final String tasaActualizadaEn;

  /// Abre el diálogo para cambiar la tasa. Si es null no se muestra el botón.
  final VoidCallback? onEditarTasa;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sinTasa = tasa <= 0;
    final color = sinTasa ? appColor(context, 'warning') : scheme.primary;
    final fecha = DateTime.tryParse(tasaActualizadaEn)?.toLocal();
    final fechaTexto = fecha == null
        ? ''
        : ' · ${fecha.day.toString().padLeft(2, '0')}/'
            '${fecha.month.toString().padLeft(2, '0')} '
            '${fecha.hour.toString().padLeft(2, '0')}:'
            '${fecha.minute.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.currency_exchange, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sinTasa
                      ? 'Tasa de cambio sin configurar'
                      : 'Tasa: Bs ${formatoTasa(tasa)} por \$',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                if (!sinTasa) ...[
                  const SizedBox(height: 2),
                  Text(
                    'los montos se muestran en USD y Bs$fechaTexto.',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (sinTasa) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Los métodos en Bs quedan bloqueados hasta configurarla.',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onEditarTasa != null)
            FilledButton(
              onPressed: onEditarTasa,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                padding: WidgetStateProperty.all(
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                backgroundColor: WidgetStateProperty.all(
                    color.withValues(alpha: 0.20)),
                foregroundColor: WidgetStateProperty.all(color),
              ),
              child: Text(sinTasa ? 'Configurar' : 'Cambiar'),
            ),
        ],
      ),
    );
  }
}
