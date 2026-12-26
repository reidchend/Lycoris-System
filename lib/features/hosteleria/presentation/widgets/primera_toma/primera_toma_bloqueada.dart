import 'package:flutter/material.dart';

import '../../../../../core/models/usuario.dart';

class PrimeraTomaBloqueada extends StatelessWidget {
  const PrimeraTomaBloqueada({
    super.key,
    required this.usuario,
    required this.onCambiarUsuario,
  });

  final Usuario? usuario;
  final VoidCallback onCambiarUsuario;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 70, color: scheme.error),
            const SizedBox(height: 16),
            const Text(
              'Solo administradores',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'La primera toma del sistema solo puede realizarse por un '
              'usuario con rol administrador. Sesión actual: '
              '${usuario?.nombre ?? '—'}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onCambiarUsuario,
              icon: const Icon(Icons.logout),
              label: const Text('Cambiar de usuario'),
            ),
          ],
        ),
      ),
    );
  }
}
