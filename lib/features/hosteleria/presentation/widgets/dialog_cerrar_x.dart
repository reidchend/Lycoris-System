import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Envuelve un [child] (por lo general un [AlertDialog]) y agrega una "X"
/// en la esquina superior derecha, al estilo de las ventanas nativas de
/// Windows, para cerrar el diálogo de forma más intuitiva.
///
/// El overlay de [showDialog] impone constraints apretados de pantalla completa
/// al builder del modal. Este widget centra el diálogo dentro de ese espacio y
/// ubica la "X" respecto al tamaño real del modal, no al de la pantalla.
class DialogoConCerrarX extends StatelessWidget {
  const DialogoConCerrarX({
    super.key,
    required this.child,
    required this.onCerrar,
  });

  final Widget child;
  final VoidCallback onCerrar;

  /// Ancho máximo del contenido del diálogo.
  static const double anchoMaximo = 1200.0;

  /// Cuánto sobresale la "X" de cada borde del modal.
  static const double _desborde = 14.0;

  /// Margen mínimo alrededor del modal para que la "X" no se corte.
  static const double _margen = 24.0;

  @override
  Widget build(BuildContext context) {
    // Anulamos el insetPadding por defecto del Dialog para que los límites
    // del [child] coincidan con la tarjeta visible y la "X" quede pegada a su
    // esquina superior derecha en lugar de flotar 40/24 px por fuera.
    return DialogTheme(
      data: DialogTheme.of(context).copyWith(insetPadding: EdgeInsets.zero),
      child: _ModalConX(
        anchoMaximo: anchoMaximo,
        desborde: _desborde,
        margen: _margen,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: anchoMaximo),
            child: child,
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: onCerrar,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.close, size: 22),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModalXParentData extends ContainerBoxParentData<RenderBox> {}

/// Layout de dos hijos: [0] el diálogo y [1] la "X" superpuesta.
class _ModalConX extends MultiChildRenderObjectWidget {
  const _ModalConX({
    required this.anchoMaximo,
    required this.desborde,
    required this.margen,
    required super.children,
  });

  final double anchoMaximo;
  final double desborde;
  final double margen;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderModalConX(
        anchoMaximo: anchoMaximo,
        desborde: desborde,
        margen: margen,
      );

  @override
  void updateRenderObject(BuildContext context, _RenderModalConX renderObject) {
    renderObject
      ..anchoMaximo = anchoMaximo
      ..desborde = desborde
      ..margen = margen;
  }
}

class _RenderModalConX extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ModalXParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ModalXParentData> {
  _RenderModalConX({
    required double anchoMaximo,
    required double desborde,
    required double margen,
  })  : _anchoMaximo = anchoMaximo,
        _desborde = desborde,
        _margen = margen;

  double _anchoMaximo;
  double get anchoMaximo => _anchoMaximo;
  set anchoMaximo(double value) {
    if (_anchoMaximo == value) return;
    _anchoMaximo = value;
    markNeedsLayout();
  }

  double _desborde;
  double get desborde => _desborde;
  set desborde(double value) {
    if (_desborde == value) return;
    _desborde = value;
    markNeedsLayout();
  }

  double _margen;
  double get margen => _margen;
  set margen(double value) {
    if (_margen == value) return;
    _margen = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ModalXParentData) {
      child.parentData = _ModalXParentData();
    }
  }

  BoxConstraints _constraintsContenido(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.max(
          0.0,
          math.min(_anchoMaximo, constraints.maxWidth - 2 * _margen),
        ),
        maxHeight: math.max(0.0, constraints.maxHeight - 2 * _margen),
      );

  @override
  double computeMinIntrinsicWidth(double height) =>
      firstChild?.getMinIntrinsicWidth(height) ?? 0.0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      firstChild?.getMaxIntrinsicWidth(height) ?? 0.0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      firstChild?.getMinIntrinsicHeight(width) ?? 0.0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      firstChild?.getMaxIntrinsicHeight(width) ?? 0.0;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final contenido = firstChild;
    if (contenido == null) return constraints.smallest;
    return constraints.constrain(
      contenido.getDryLayout(_constraintsContenido(constraints)),
    );
  }

  @override
  void performLayout() {
    final contenido = firstChild;
    final cerrar = contenido == null
        ? null
        : (contenido.parentData! as _ModalXParentData).nextSibling;
    if (contenido == null || cerrar == null) {
      size = constraints.smallest;
      return;
    }

    contenido.layout(_constraintsContenido(constraints), parentUsesSize: true);
    cerrar.layout(constraints.loosen(), parentUsesSize: true);

    size = constraints.constrain(contenido.size);
    // El overlay pasa constraints apretados (pantalla completa), así que
    // centramos el diálogo dentro de [size] en vez de anclarlo a Offset.zero.
    final offset = Offset(
      (size.width - contenido.size.width) / 2,
      (size.height - contenido.size.height) / 2,
    );
    (contenido.parentData! as _ModalXParentData).offset = offset;
    // La "X" se pinta encima (segundo hijo) y sobresale del borde superior
    // derecho del modal, sin depender del tamaño de la pantalla.
    (cerrar.parentData! as _ModalXParentData).offset = Offset(
      offset.dx + contenido.size.width - cerrar.size.width + _desborde,
      offset.dy - _desborde,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }
}
