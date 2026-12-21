import 'package:flutter/material.dart';

/// Envuelve un [child] (por lo general un [AlertDialog]) y agrega una "X"
/// en la esquina superior derecha, al estilo de las ventanas nativas de
/// Windows, para cerrar el diálogo de forma más intuitiva.
class DialogoConCerrarX extends StatelessWidget {
  const DialogoConCerrarX({
    super.key,
    required this.child,
    required this.onCerrar,
  });

  final Widget child;
  final VoidCallback onCerrar;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: -10,
          right: -10,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onCerrar,
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.close, size: 20),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
