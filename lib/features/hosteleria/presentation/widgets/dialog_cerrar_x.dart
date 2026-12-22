import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Envuelve un [child] (por lo general un [AlertDialog]) y agrega una "X"
/// en la esquina superior derecha, al estilo de las ventanas nativas de
/// Windows, para cerrar el diálogo de forma más intuitiva.
///
/// A diferencia de un [Stack], el layout interno **se dimensiona al tamaño
/// del diálogo** en lugar de expandirse a toda la pantalla. Así el [Dialog]
/// subyacente sigue centrando el modal y la "X" queda anclada a la esquina
/// superior derecha del modal, no a la de la pantalla.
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

  @override
  Widget build(BuildContext context) {
    return _ModalConX(
      anchoMaximo: anchoMaximo,
      desborde: _desborde,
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
    );
  }
}

class _ModalXParentData extends ContainerBoxParentData<RenderBox> {}

/// Layout de dos hijos: [0] el diálogo y [1] la "X" superpuesta.
class _ModalConX extends MultiChildRenderObjectWidget {
  const _ModalConX({
    required this.anchoMaximo,
    required this.desborde,
    required super.children,
  });

  final double anchoMaximo;
  final double desborde;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderModalConX(anchoMaximo: anchoMaximo, desborde: desborde);

  @override
  void updateRenderObject(BuildContext context, _RenderModalConX renderObject) {
    renderObject
      ..anchoMaximo = anchoMaximo
      ..desborde = desborde;
  }
}

class _RenderModalConX extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ModalXParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ModalXParentData> {
  _RenderModalConX({
    required double anchoMaximo,
    required double desborde,
  })  : _anchoMaximo = anchoMaximo,
        _desborde = desborde;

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

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ModalXParentData) {
      child.parentData = _ModalXParentData();
    }
  }

  BoxConstraints _constraintsContenido(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.min(_anchoMaximo, constraints.maxWidth),
        maxHeight: constraints.maxHeight,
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
    (contenido.parentData! as _ModalXParentData).offset = Offset.zero;
    // La "X" se pinta encima (segundo hijo) y sobresale del borde superior
    // derecho del modal, sin depender del tamaño de la pantalla.
    (cerrar.parentData! as _ModalXParentData).offset = Offset(
      size.width - cerrar.size.width + _desborde,
      -_desborde,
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
