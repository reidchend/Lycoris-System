import 'package:flutter/material.dart';

import '../widgets/dialog_cerrar_x.dart';

/// Diálogo de confirmación genérico para acciones destructivas o importantes.
///
/// Devuelve `true` si el usuario confirma, `false` si cancela o cierra.
Future<bool> showDialogoConfirmacion(
  BuildContext context, {
  required String titulo,
  required String mensaje,
  String textoConfirmar = 'Confirmar',
  String textoCancelar = 'Cancelar',
  Color? colorConfirmar,
}) async {
  final resultado = await showDialog<bool>(
    context: context,
    builder: (_) => DialogoConCerrarX(
      onCerrar: () => Navigator.pop(context, false),
      child: AlertDialog(
        title: Text(titulo),
        content: Text(mensaje),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(textoCancelar),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorConfirmar,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(textoConfirmar),
          ),
        ],
      ),
    ),
  );
  return resultado ?? false;
}
