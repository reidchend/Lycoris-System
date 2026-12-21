import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';

/// Totales del panel de cobro: a cubrir, cobros agregados y restante/sobra,
/// con el estado del cobro. Diseñado para que importe, cobros y restante
/// sean lo primero que el usuario vea.
class PagoResumenTotales extends StatelessWidget {
  const PagoResumenTotales({
    super.key,
    required this.total,
    required this.credito,
    required this.totalCobros,
    required this.restante,
    required this.sobra,
  });

  /// Total de la deuda que se está cobrando (en USD).
  final double total;

  /// Saldo a favor que se aplica además de los cobros.
  final double credito;

  /// Suma de los cobros agregados por el usuario.
  final double totalCobros;

  /// `total - credito - totalCobros` (negativo si sobra).
  final double restante;
  final double sobra;

  /// El cobro está completo cuando no falta nada por pagar.
  bool get cubierto => restante <= 0.005;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cubierto = this.cubierto;
    late final IconData icono;
    late final Color color;
    late final String texto;
    if (total <= 0.005) {
      (icono, color, texto) = (
        Icons.check_circle_outline,
        appColor(context, 'success'),
        'No se necesita cobro.',
      );
    } else if (cubierto && sobra > 0.005) {
      (icono, color, texto) = (
        Icons.account_balance_wallet_outlined,
        appColor(context, 'success'),
        'Sobra ${formatoMoneda(sobra)} a favor del cliente.',
      );
    } else if (cubierto) {
      (icono, color, texto) = (
        Icons.check_circle_outline,
        appColor(context, 'success'),
        'Deuda seleccionada saldada.',
      );
    } else if (totalCobros <= 0.005) {
      (icono, color, texto) = (
        Icons.info_outline,
        scheme.onSurfaceVariant,
        'Sin cobros agregados todavía.',
      );
    } else {
      (icono, color, texto) = (
        Icons.warning_amber_outlined,
        appColor(context, 'warning'),
        'Faltan ${formatoMoneda(restante)} por cubrir.',
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Bloque de totales: el más visible del panel.
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
            border:
                Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _filaTotal(context, 'Total a cubrir', formatoMoneda(total),
                  color: scheme.primary, bold: true),
              if (credito > 0.005) ...[
                const SizedBox(height: 6),
                _filaTotal(
                  context,
                  'Saldo a favor aplicado',
                  '- ${formatoMoneda(credito)}',
                  color: appColor(context, 'success'),
                  bold: true,
                ),
              ],
              if (totalCobros > 0) ...[
                const SizedBox(height: 6),
                _filaTotal(
                  context,
                  'Cobros agregados',
                  formatoMoneda(totalCobros),
                  color: appColor(context, 'accent'),
                  bold: true,
                ),
              ],
              const SizedBox(height: 8),
              _filaTotal(
                context,
                restante < 0 ? 'Sobra' : 'Restante',
                formatoMoneda(restante.abs()),
                color: cubierto ? appColor(context, 'success') : scheme.error,
                bold: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Estado del cobro, más compacto y sutil.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.30)),
          ),
          child: Row(
            children: [
              Icon(icono, size: 16, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  texto,
                  style: TextStyle(color: color, fontSize: 11.5),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filaTotal(
    BuildContext context,
    String label,
    String valor, {
    Color? color,
    bool bold = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          valor,
          textAlign: TextAlign.right,
          style: TextStyle(
            fontSize: bold ? 15 : 13,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
            color: color ?? scheme.onSurface,
          ),
        ),
      ],
    );
  }
}
