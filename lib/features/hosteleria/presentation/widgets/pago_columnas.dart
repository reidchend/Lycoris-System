import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Altura del contenido de los modales de pago.
///
/// Se fija PROPORCIONALMENTE a la pantalla para que el diálogo no cambie de
/// tamaño al abrir el formulario de un método, agregar cobros o volver al grid.
double alturaContenidoPago(BuildContext context) {
  final altoPantalla = MediaQuery.sizeOf(context).height;
  return math.min(660.0, math.max(360.0, altoPantalla * 0.72));
}

/// Panel de pago con dos paneles laterales en pantallas anchas y una sola
/// columna apilada en pantallas estrechas.
///
/// Se usa tanto en el modal de pagar cuentas/grupo como en el paso 2 del
/// check-in, para que ambos compartan el mismo modelo de distribución.
class PanelPagoDosColumnas extends StatelessWidget {
  const PanelPagoDosColumnas({
    super.key,
    required this.izquierda,
    required this.derecha,
  });

  /// Contenido izquierdo: selección de deudas / resumen de la estancia.
  final Widget izquierda;

  /// Contenido derecho: formulario de cobro con métodos de pago.
  final Widget derecha;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final dosColumnas = constraints.maxWidth >= 720;
        if (dosColumnas) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: izquierda),
              const SizedBox(width: 18),
              Expanded(flex: 7, child: derecha),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            izquierda,
            const SizedBox(height: 12),
            derecha,
          ],
        );
      },
    );
  }
}
