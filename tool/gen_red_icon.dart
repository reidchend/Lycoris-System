import 'dart:io';
import 'package:image/image.dart';

void main() {
  final inputFile = File('../assets/icono_morado.png');
  if (!inputFile.existsSync()) {
    print('No se encuentra assets/icono_morado.png');
    exit(1);
  }

  final bytes = inputFile.readAsBytesSync();
  final image = decodeImage(bytes);
  if (image == null) {
    print('No se pudo decodificar la imagen');
    exit(1);
  }

  // Convertir a rojo: mantener solo el canal rojo, poner verde/azul a 0
  // Para iconos con transparencia, preservar alpha
  final redImage = Image(width: image.width, height: image.height);
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final p = image.getPixel(x, y);
      final a = p.a;
      // Tint rojo: mantener luminosidad en canal rojo
      final r = p.r;
      redImage.setPixelRgba(x, y, r, 0, 0, a);
    }
  }

  final outputFile = File('../assets/icono_rojo.png');
  outputFile.writeAsBytesSync(encodePng(redImage));
  print('Generado assets/icono_rojo.png (${redImage.width}x${redImage.height})');
}
