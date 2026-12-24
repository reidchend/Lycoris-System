/// Stub mínimo del módulo WhatsApp.
///
/// Este archivo es un placeholder para permitir la compilación cuando el
/// módulo WhatsApp aún no está implementado. [whatsappRepoProvider] retorna
/// `null`, por lo que cualquier intento de usar WhatsApp lanzará una
/// excepción controlada que se muestra como SnackBar en la UI.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Repositorio de WhatsApp (stub: no implementado).
class WhatsAppRepository {
  /// Sube una imagen de plato (stub: lanza UnsupportedError).
  Future<String> subirImagenPlato({
    required String nombreArchivo,
    required List<int> bytes,
  }) async {
    throw UnsupportedError('Módulo WhatsApp no implementado');
  }
}

/// Proveedor de WhatsApp (stub: retorna null).
final whatsappRepoProvider = Provider<WhatsAppRepository?>((ref) => null);
