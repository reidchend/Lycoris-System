import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/hostel_estancia_calculos.dart';

void main() {
  group('calcularSalidaEstancia', () {
    test('llegada de madrugada sale a las 12:00 del mismo día', () {
      final r = calcularSalidaEstancia(DateTime(2026, 3, 10, 1));
      expect(r.esMadrugada, isTrue);
      expect(r.permiteAnticipada, isFalse);
      expect(r.salida, DateTime(2026, 3, 10, 12));
      expect(r.noches, 1);
    });

    test('llegada a las 05:59 sigue saliendo el mismo día a las 12:00', () {
      final r = calcularSalidaEstancia(DateTime(2026, 3, 10, 5, 59));
      expect(r.esMadrugada, isTrue);
      expect(r.salida, DateTime(2026, 3, 10, 12));
    });

    test('llegada a las 06:00 ofrece entrada anticipada', () {
      final r = calcularSalidaEstancia(DateTime(2026, 3, 10, 6));
      expect(r.permiteAnticipada, isTrue);
      expect(r.salidaBase, DateTime(2026, 3, 10, 12));
      expect(r.salidaConAnticipada, DateTime(2026, 3, 11, 12));
      expect(r.salida, DateTime(2026, 3, 11, 12));
    });

    test('anticipada con salida solicitada el mismo día usa el día siguiente',
        () {
      expect(
        salidaParaEstancia(
          entrada: DateTime(2026, 3, 10, 7, 30),
          fechaSalidaSolicitada: DateTime(2026, 3, 10),
        ),
        DateTime(2026, 3, 11, 12),
      );
    });

    test('rechazar anticipada deja la salida a las 12:00 del mismo día', () {
      final salida = salidaParaEstancia(
        entrada: DateTime(2026, 3, 10, 7, 30),
        fechaSalidaSolicitada: DateTime(2026, 3, 11),
        aceptaAnticipada: false,
      );
      expect(salida, DateTime(2026, 3, 10, 12));
    });

    test('llegada posterior al mediodía sale al día siguiente a las 12:00', () {
      final r = calcularSalidaEstancia(DateTime(2026, 3, 10, 13, 45));
      expect(r.permiteAnticipada, isFalse);
      expect(r.salida, DateTime(2026, 3, 11, 12));
      expect(
        salidaParaEstancia(
          entrada: DateTime(2026, 3, 10, 13, 45),
          fechaSalidaSolicitada: DateTime(2026, 3, 10),
        ),
        DateTime(2026, 3, 11, 12),
      );
    });

    test('renovación siempre ancla a las 12:00', () {
      expect(
        salidaRenovada(DateTime(2026, 3, 10, 1), 2),
        DateTime(2026, 3, 12, 12),
      );
      expect(
        salidaRenovada(DateTime(2026, 3, 11, 12), 1),
        DateTime(2026, 3, 12, 12),
      );
    });
  });
}
