import 'package:flutter/material.dart';

/// Envuelve un [child] (por lo general un [AlertDialog]) y agrega una "X"
/// en la esquina superior derecha, al estilo de las ventanas nativas de
/// Windows, para cerrar el diálogo de forma más intuitiva.
///
/// El [child] se limita a un ancho máximo para que la "X" quede anclada a la
/// esquina superior derecha del *modal* y no a la esquina de la pantalla.
class DialogoConCerrarX extends StatelessWidget {
  const DialogoConCerrarX({
    super.key,
    required this.child,
    required this.onCerrar,
  });

  final Widget child;
  final VoidCallback onCerrar;

  /// Ancho máximo del contenido del diálogo. Más allá de esto la X seguiría
  /// pegada a la pantalla en lugar de al modal.
  static const double _anchoMaximo = 1200.0;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Limitamos el ancho del child para que el Stack no se expanda hasta
        // el borde de la pantalla y la X quede siempre en la esquina del modal.
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: _anchoMaximo),
          child: child,
        ),
        Positioned(
          top: -14,
          right: -14,
          child: Material(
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
        ),
      ],
    );
  }
}
