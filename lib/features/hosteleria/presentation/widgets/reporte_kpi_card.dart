import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';

/// Tarjeta de KPI para el dashboard de reportes.
class KpiCard extends StatelessWidget {
  const KpiCard({
    super.key,
    required this.titulo,
    required this.valor,
    this.subtitulo,
    this.icono,
    this.color,
    this.tendencia,
    this.esMoneda = false,
    this.esPorcentaje = false,
  });

  final String titulo;
  final double valor;
  final String? subtitulo;
  final IconData? icono;
  final Color? color;
  final double? tendencia; // + = mejora, - = empeora
  final bool esMoneda;
  final bool esPorcentaje;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.primary;
    final formato = esMoneda
        ? formatoMoneda(valor)
        : esPorcentaje
            ? '${valor.toStringAsFixed(1)}%'
            : valor.toStringAsFixed(valor.truncateToDouble() == valor ? 0 : 1);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icono != null) ...[
                  Icon(icono, size: 20, color: c),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    titulo,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (tendencia != null)
                  Icon(
                    tendencia! >= 0 ? Icons.trending_up : Icons.trending_down,
                    size: 16,
                    color: tendencia! >= 0
                        ? const Color(0xFF4CAF50)
                        : scheme.error,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              formato,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: c,
              ),
            ),
            if (subtitulo != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitulo!,
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Fila de 4 KPIs responsiva.
class KpiRow extends StatelessWidget {
  const KpiRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final ancho = constraints.maxWidth;
        // 4 en escritorio, 2 en tablet, 1 en móvil
        final cruzar = ancho >= 900 ? 4 : ancho >= 600 ? 2 : 1;
        return GridView.count(
          crossAxisCount: cruzar,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 2.2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: children,
        );
      },
    );
  }
}
