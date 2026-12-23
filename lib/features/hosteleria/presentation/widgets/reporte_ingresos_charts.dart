import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/hostel_reporte_repository.dart';

/// Gráfico de barras de ingresos por tipo de habitación.
class IngresosPorTipoChart extends StatelessWidget {
  const IngresosPorTipoChart({
    super.key,
    required this.datos,
    this.alto = 220,
  });

  final List<IngresoPorTipo> datos;
  final double alto;

  @override
  Widget build(BuildContext context) {
    if (datos.isEmpty) {
      return SizedBox(
        height: alto,
        child: const Center(child: Text('Sin datos de ingresos por tipo')),
      );
    }

    final maxVal = datos.map((d) => d.total).reduce((a, b) => a > b ? a : b);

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
                'Ingresos (USD)',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 32, right: 8),
              child: CustomPaint(
                painter: _BarrasIngresosPainter(
                  datos: datos,
                  maxValor: maxVal > 0 ? maxVal : 1.0,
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

class _BarrasIngresosPainter extends CustomPainter {
  _BarrasIngresosPainter({
    required this.datos,
    required this.maxValor,
  });

  final List<IngresoPorTipo> datos;
  final double maxValor;

  @override
  void paint(Canvas canvas, Size size) {
    if (datos.isEmpty) return;
    final anchoBarra = (size.width / datos.length) * 0.7;
    final espacio = (size.width / datos.length) * 0.3;

    for (var i = 0; i < datos.length; i++) {
      final d = datos[i];
      final x = i * (anchoBarra + espacio) + espacio / 2;
      final h = (d.total / maxValor) * size.height;
      final y = size.height - h;

      // Color por posición (paleta consistente)
      final colores = [
        const Color(0xFF7C4DFF),
        const Color(0xFF00BCD4),
        const Color(0xFF4CAF50),
        const Color(0xFFFF9800),
        const Color(0xFFE91E63),
        const Color(0xFF607D8B),
      ];
      final color = colores[i % colores.length];

      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, anchoBarra, h),
        const Radius.circular(4),
      );
      canvas.drawRRect(rect, paint);

      // Valor
      final tp = TextPainter(
        text: TextSpan(
          text: formatoMoneda(d.total),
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

      // Etiqueta tipo (rotada) - simplificada sin theme
      final tpLabel = TextPainter(
        text: TextSpan(
          text: d.tipo,
          style: TextStyle(
            fontSize: 9,
            color: Colors.grey[600],
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      tpLabel.layout();
    }
  }

  @override
  bool shouldRepaint(covariant _BarrasIngresosPainter old) =>
      old.datos != datos || old.maxValor != maxValor;
}

/// Gráfico de ingresos por día (línea de área).
class IngresosPorDiaChart extends StatelessWidget {
  const IngresosPorDiaChart({
    super.key,
    required this.datos,
    this.alto = 200,
  });

  final List<IngresoDia> datos;
  final double alto;

  @override
  Widget build(BuildContext context) {
    if (datos.isEmpty) {
      return SizedBox(
        height: alto,
        child: const Center(child: Text('Sin datos de ingresos diarios')),
      );
    }

    final maxVal = datos.map((d) => d.total).reduce((a, b) => a > b ? a : b);

    return SizedBox(
      height: alto,
      child: CustomPaint(
        painter: _LineaIngresosPainter(
          datos: datos,
          maxValor: maxVal > 0 ? maxVal : 1.0,
          color: Theme.of(context).colorScheme.primary,
        ),
        child: Container(),
      ),
    );
  }
}

class _LineaIngresosPainter extends CustomPainter {
  _LineaIngresosPainter({
    required this.datos,
    required this.maxValor,
    required this.color,
  });

  final List<IngresoDia> datos;
  final double maxValor;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (datos.length < 2) return;

    final path = Path();
    final pathArea = Path();

    for (var i = 0; i < datos.length; i++) {
      final x = (i / (datos.length - 1)) * size.width;
      final y = size.height - (datos[i].total / maxValor) * size.height * 0.85;
      if (i == 0) {
        path.moveTo(x, y);
        pathArea.moveTo(x, size.height);
        pathArea.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        pathArea.lineTo(x, y);
      }
    }
    pathArea.lineTo(size.width, size.height);
    pathArea.close();

    // Área
    final paintArea = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..style = PaintingStyle.fill;
    canvas.drawPath(pathArea, paintArea);

    // Línea
    final paintLine = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, paintLine);

    // Puntos
    final paintPunto = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    for (var i = 0; i < datos.length; i++) {
      final x = (i / (datos.length - 1)) * size.width;
      final y = size.height - (datos[i].total / maxValor) * size.height * 0.85;
      canvas.drawCircle(Offset(x, y), 4, paintPunto);
    }
  }

  @override
  bool shouldRepaint(covariant _LineaIngresosPainter old) =>
      old.datos != datos || old.maxValor != maxValor;
}

/// Tabla de ingresos por tipo.
class IngresosPorTipoTable extends StatelessWidget {
  const IngresosPorTipoTable({
    super.key,
    required this.datos,
  });

  final List<IngresoPorTipo> datos;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.category, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Ingresos por tipo de habitación',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (var i = 0; i < datos.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            _FilaIngresoTipo(dato: datos[i]),
          ],
          if (datos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Sin datos',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}

class _FilaIngresoTipo extends StatelessWidget {
  const _FilaIngresoTipo({required this.dato});

  final IngresoPorTipo dato;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colores = [
      const Color(0xFF7C4DFF),
      const Color(0xFF00BCD4),
      const Color(0xFF4CAF50),
      const Color(0xFFFF9800),
      const Color(0xFFE91E63),
    ];
    // No tenemos índice aquí, usamos hash del nombre para color consistente
    final color = colores[dato.tipo.hashCode % colores.length];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              dato.tipo,
              style: TextStyle(fontSize: 13, color: scheme.onSurface),
            ),
          ),
          Text(
            '${dato.estancias} est.',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Text(
            formatoMoneda(dato.total),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tabla de top huéspedes.
class TopHuespedesTable extends StatelessWidget {
  const TopHuespedesTable({
    super.key,
    required this.datos,
    this.limite = 10,
  });

  final List<TopHuesped> datos;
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
                Icon(Icons.emoji_events, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Top $limite huéspedes por gasto',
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
            _FilaTopHuesped(posicion: i + 1, dato: mostrar[i]),
          ],
          if (datos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Sin datos',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}

class _FilaTopHuesped extends StatelessWidget {
  const _FilaTopHuesped({required this.posicion, required this.dato});

  final int posicion;
  final TopHuesped dato;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Color? colorPos;
    if (posicion == 1) colorPos = const Color(0xFFFFD700);
    if (posicion == 2) colorPos = const Color(0xFFC0C0C0);
    if (posicion == 3) colorPos = const Color(0xFFCD7F32);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '$posicion.',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colorPos ?? scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.right,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dato.nombre,
                  style: TextStyle(fontSize: 13, color: scheme.onSurface),
                ),
                Text(
                  '${dato.estancias} estancias',
                  style:
                      TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Text(
            formatoMoneda(dato.totalGasto),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tabla de ingresos por grupo.
class IngresosPorGrupoTable extends StatelessWidget {
  const IngresosPorGrupoTable({
    super.key,
    required this.datos,
  });

  final List<IngresoPorGrupo> datos;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.groups, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Ingresos por grupo / empresa',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (var i = 0; i < datos.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            _FilaIngresoGrupo(dato: datos[i]),
          ],
          if (datos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Sin grupos con ingresos en el periodo',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}

class _FilaIngresoGrupo extends StatelessWidget {
  const _FilaIngresoGrupo({required this.dato});

  final IngresoPorGrupo dato;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: scheme.primary.withValues(alpha: 0.15),
            child: Icon(Icons.business, size: 16, color: scheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dato.grupo,
                  style: TextStyle(fontSize: 13, color: scheme.onSurface),
                ),
                Text(
                  '${dato.estancias} estancias',
                  style:
                      TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Text(
            formatoMoneda(dato.total),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}
