import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';

/// Opción de entrada anticipada que aparece cuando la llegada está entre
/// 06:00 y 12:00. La salida se mantiene al día siguiente a las 12:00 y el
/// cargo puede eximirse mediante una excepción de recepción (sin nota).
class EntradaAnticipadaSeccion extends StatelessWidget {
  const EntradaAnticipadaSeccion({
    super.key,
    required this.visible,
    required this.entradaAnticipada,
    required this.excepcionAnticipada,
    required this.costoAnticipada,
    required this.salida,
    required this.guardando,
    required this.onAceptarChanged,
    required this.onExcepcionChanged,
  });

  final bool visible;
  final bool entradaAnticipada;
  final bool excepcionAnticipada;
  final double costoAnticipada;
  final DateTime salida;
  final bool guardando;
  final ValueChanged<bool> onAceptarChanged;
  final ValueChanged<bool> onExcepcionChanged;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final salidaTexto = '${salida.day.toString().padLeft(2, '0')}/'
        '${salida.month.toString().padLeft(2, '0')}/${salida.year} · 12:00';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.wifi_tethering_outlined,
                    size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Entrada anticipada',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Llegó antes de las 12:00. Puede salir $salidaTexto con un cargo único de ${formatoMoneda(costoAnticipada)}.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            SwitchListTile(
              value: entradaAnticipada,
              onChanged: guardando ? null : onAceptarChanged,
              title: const Text('Aceptar entrada anticipada'),
              subtitle: Text(
                entradaAnticipada
                    ? 'Salida prevista: $salidaTexto'
                    : 'Sin anticipada: salida hoy a las 12:00',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
            if (entradaAnticipada)
              SwitchListTile(
                value: excepcionAnticipada,
                onChanged: guardando ? null : onExcepcionChanged,
                title: const Text('Excepción: no cobrar el cargo'),
                subtitle: Text(
                  excepcionAnticipada
                      ? 'Se conserva la salida al día siguiente sin cargo.'
                      : 'Cargo a agregar: ${formatoMoneda(costoAnticipada)}',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
