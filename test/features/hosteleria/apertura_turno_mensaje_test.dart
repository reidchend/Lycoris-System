import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/hostel_apertura_turno_mensaje.dart';

/// El ejemplo acordado con administración para el saludo de apertura de
/// turno en el grupo de WhatsApp de Hostelería.
void main() {
  test('turno vespertino 5PM-7AM con tasa (ejemplo acordado)', () {
    final msg = mensajeAperturaTurnoWhatsapp(
      apertura: DateTime(2026, 12, 28, 17, 5),
      operador: 'Dervis',
      tasa: 949.22,
    );
    // El mensaje termina en '\n' (writeln): se recorta antes de partir.
    expect(msg.trimRight().split('\n'), [
      '*BUENAS TARDES*',
      '28/12/2026',
      '*DERVIS*',
      '5PM-7AM',
      '*TASA: 949,22bs*',
    ]);
  });

  test('turno matutino 7AM-5PM saluda buenos días', () {
    final msg = mensajeAperturaTurnoWhatsapp(
      apertura: DateTime(2026, 12, 28, 7, 0),
      operador: 'manuel',
      tasa: 0,
    );
    expect(msg.trimRight().split('\n'), [
      '*BUENOS DIAS*',
      '28/12/2026',
      '*MANUEL*',
      '7AM-5PM',
    ]);
  });

  test('apertura nocturna saluda buenas noches y es 5PM-7AM', () {
    final msg = mensajeAperturaTurnoWhatsapp(
      apertura: DateTime(2026, 12, 28, 20, 30),
      operador: 'Ana María',
      tasa: 100,
    );
    final lineas = msg.split('\n');
    expect(lineas[0], '*BUENAS NOCHES*');
    expect(lineas[2], '*ANA MARÍA*');
    expect(lineas[3], '5PM-7AM');
    expect(lineas[4], '*TASA: 100bs*');
  });

  test('sin tasa configurada se omite la línea de tasa', () {
    final msg = mensajeAperturaTurnoWhatsapp(
      apertura: DateTime(2026, 1, 5, 12, 0),
      operador: 'Pedro',
    );
    expect(msg, '*BUENAS TARDES*\n05/01/2026\n*PEDRO*\n5PM-7AM\n');
    expect(msg, isNot(contains('TASA')));
  });

  test('mediodía exacto es buenas tardes', () {
    final msg = mensajeAperturaTurnoWhatsapp(
      apertura: DateTime(2026, 3, 10, 12, 0),
      operador: 'Luis',
      tasa: 50.5,
    );
    expect(msg.split('\n')[0], '*BUENAS TARDES*');
    expect(msg.split('\n')[4], '*TASA: 50,50bs*');
  });
}
