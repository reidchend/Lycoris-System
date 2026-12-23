import 'dart:io' show File;

import 'package:flutter/material.dart';

/// Campo para la URL de la imagen de un plato, selección desde galería y
/// previsualización. La lógica de subida vive en el diálogo / repositorio.
class PlatoImagenField extends StatelessWidget {
  const PlatoImagenField({
    super.key,
    required this.controller,
    required this.imagenLocal,
    required this.subiendo,
    required this.onPick,
    required this.onClear,
  });

  final TextEditingController controller;
  final File? imagenLocal;
  final bool subiendo;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = controller.text.trim();
    final esUrlAbsoluta =
        url.startsWith('http://') || url.startsWith('https://');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'IMAGEN DEL PLATO',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'URL de imagen (opcional)',
                  hintText: 'https://... o /menu/uploads/...',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: subiendo
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    )
                  : Icon(Icons.photo_library_outlined, color: scheme.primary),
              tooltip: 'Seleccionar y subir imagen',
              onPressed: subiendo ? null : onPick,
            ),
            if (imagenLocal != null || url.isNotEmpty)
              IconButton(
                icon: Icon(Icons.delete_outline, color: scheme.error),
                tooltip: 'Quitar imagen',
                onPressed: subiendo ? null : onClear,
              ),
          ],
        ),
        if (imagenLocal != null) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              imagenLocal!,
              height: 150,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Icon(
                Icons.broken_image_outlined,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ] else if (esUrlAbsoluta) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              url,
              height: 150,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'No se pudo previsualizar la imagen.',
                  style: TextStyle(fontSize: 12, color: scheme.error),
                ),
              ),
            ),
          ),
        ] else if (url.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.check_circle_outline, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Text(
                'Imagen guardada en el servidor.',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
