import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/hostel_reporte_repository.dart';

/// Gráfico de barras simple de ocupación por día.
class OcupacionBarChart extends StatelessWidget {
  const OcupacionBarChart({
    super.key,
    required this.datos,
    this.alto = 220,
  });

  final List<OcupacionDia> datos;
  final double alto;

  @override
  Widget build(BuildContext context) {
    if (datos.isEmpty) {
      return SizedBox(
        height: alto,
        child: const Center(child: Text('Sin datos de ocupación')),
      );
    }

    final maxPct = datos.map((d) => d.porcentaje).reduce((a, b) => a > b ? a : b);
    final escala = maxPct > 0 ? maxPct : 100.0;

    return SizedBox(
      height: alto,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Eje Y
          RotatedBox(
            quarterTurns: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 40),
              child: Text(
                'Ocupación %',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          // Barras
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 32, right: 8),
              child: CustomPaint(
                painter: _BarrasPainter(
                  datos: datos,
                  maxValor: escala,
                  color: Theme.of(context).colorScheme.primary,
                ),
                child: Container(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BarrasPainter extends CustomPainter {
  _BarrasPainter({
    required this.datos,
    required this.maxValor,
    required this.color,
  });

  final List<OcupacionDia> datos;
  final double maxValor;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (datos.isEmpty) return;
    final anchoBarra = (size.width / datos.length) * 0.7;
    final espacio = (size.width / datos.length) * 0.3;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final paintTexto = Paint()
      ..color = color.withValues(alpha: 0.8)
      ..style = PaintingStyle.fill;

    for (var i = 0; i < datos.length; i++) {
      final d = datos[i];
      final x = i * (anchoBarra + espacio) + espacio / 2;
      final h = (d.porcentaje / maxValor) * size.height;
      final y = size.height - h;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, anchoBarra, h),
        const Radius.circular(4),
      );
      canvas.drawRRect(rect, paint);

      // Valor encima de la barra
      final tp = TextPainter(
        text: TextSpan(
          text: '${d.porcentaje.toStringAsFixed(0)}%',
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      tp.layout();
      tp.paint(canvas, Offset(x + (anchoBarra - tp.width) / 2, y - 14));
    }
  }

  @override
  bool shouldRepaint(covariant _BarrasPainter old) =>
      old.datos != datos || old.maxValor != maxValor;
}

/// Lista de ocupación por día (alternativa a gráfico).
class OcupacionDiaList extends StatelessWidget {
  const OcupacionDiaList({
    super.key,
    required this.datos,
    this.limite = 14,
  });

  final List<OcupacionDia> datos;
  final int limite;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mostrar = datos.take(limite).toList();

    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.calendar_today, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Ocupación diaria',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (var i = 0; i < mostrar.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            _FilaOcupacionDia(dato: mostrar[i]),
          ],
        ],
      ),
    );
  }
}

class _FilaOcupacionDia extends StatelessWidget {
  const _FilaOcupacionDia({required this.dato});

  final OcupacionDia dato;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pct = dato.porcentaje.clamp(0.0, 100.0);
    final colorBarra = pct >= 80
        ? const Color(0xFF4CAF50)
        : pct >= 50
            ? const Color(0xFFFF9800)
            : scheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(
              '${dato.dia.day.toString().padLeft(2, '0')}/${dato.dia.month.toString().padLeft(2, '0')}',
              style: TextStyle(fontSize: 12, color: scheme.onSurface),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${dato.ocupadas}/${dato.totalHabitaciones}',
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${pct.toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorBarra,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: pct / 100,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  backgroundColor: scheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation(colorBarra),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
