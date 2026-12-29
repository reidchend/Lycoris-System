import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/data/postgres_service.dart';
import 'package:control_entradas_salidas/core/data/sql_session.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_whatsapp_avisos.dart';
import 'package:control_entradas_salidas/features/whatsapp/data/whatsapp_repository.dart';

class _DummySession implements SqlSession {
  @override
  Future<SqlResult> execute(String sql, {List<Object?>? parameters}) {
    throw UnimplementedError();
  }

  @override
  Future<T> runTx<T>(Future<T> Function(SqlSession tx) action) {
    throw UnimplementedError();
  }
}

class _FakeWhatsappRepository extends WhatsappRepository {
  _FakeWhatsappRepository() : super(PostgresService(_DummySession()));

  final List<String> mensajesHosteleria = [];

  @override
  Future<bool> enviarHosteleria(String mensaje) async {
    mensajesHosteleria.add(mensaje);
    return true;
  }
}

HostelReserva _reserva(DateTime ingreso, {String? huesped = 'Juan Pérez'}) {
  return HostelReserva(
    id: 10,
    habitacionId: 5,
    huespedId: 20,
    fechaIngreso: ingreso,
    fechaSalida: DateTime(ingreso.year, ingreso.month, ingreso.day + 1, 12),
    estado: HostelReservaEstado.reservada,
    huespedNombre: huesped,
    habitacionNumero: '05',
  );
}

void main() {
  final ahora = DateTime(2026, 12, 29, 15, 30); // martes 29/12/2026 15:30

  group('esReservaFuturaParaWhatsapp', () {
    test('entrada HOY no se envía a ninguna hora del día', () {
      for (final hora in [0, 1, 8, 12, 15, 23]) {
        final r = _reserva(DateTime(2026, 12, 29, hora, 45));
        expect(esReservaFuturaParaWhatsapp(r, ahora: ahora), isFalse,
            reason: 'entrada hoy a las $hora:45');
      }
      // Incluso si se registra 1 minuto después de medianoche, sigue siendo hoy.
      expect(
        esReservaFuturaParaWhatsapp(
          _reserva(DateTime(2026, 12, 29, 0, 1)),
          ahora: DateTime(2026, 12, 29, 0, 0),
        ),
        isFalse,
      );
    });

    test('entrada MAÑANA en adelante sí se envía (no solo mañana)', () {
      final fechas = [
        DateTime(2026, 12, 30, 0, 0), // mañana apenas empieza el día
        DateTime(2026, 12, 30, 14, 0), // mañana en la tarde
        DateTime(2026, 12, 30, 23, 59), // mañana al final del día
        DateTime(2026, 12, 31), // pasado mañana
        DateTime(2027, 1, 5), // cambio de año
        DateTime(2027, 3, 15), // meses después
      ];
      for (final f in fechas) {
        expect(esReservaFuturaParaWhatsapp(_reserva(f), ahora: ahora), isTrue,
            reason: 'entrada $f');
      }
    });

    test('entradas en fechas pasadas no se envían', () {
      for (final f in [
        DateTime(2026, 12, 28, 23, 59),
        DateTime(2026, 12, 1),
        DateTime(2025, 12, 29),
      ]) {
        expect(esReservaFuturaParaWhatsapp(_reserva(f), ahora: ahora), isFalse);
      }
    });

    test('sin ahora explícito usa la fecha actual del sistema', () {
      final now = DateTime.now();
      final hoy = DateTime(now.year, now.month, now.day, 18);
      final manana = DateTime(now.year, now.month, now.day + 1, 9);
      expect(esReservaFuturaParaWhatsapp(_reserva(hoy)), isFalse);
      expect(esReservaFuturaParaWhatsapp(_reserva(manana)), isTrue);
    });
  });

  group('HostelWhatsappAvisos.enviarReservaNueva', () {
    test('NO envía a WhatsApp si la reserva es para el mismo día', () async {
      final wa = _FakeWhatsappRepository();
      final avisos = HostelWhatsappAvisos(wa);

      final okHoyManana = await avisos.enviarReservaNueva(
        _reserva(DateTime(2026, 12, 29, 8)),
        ahora: ahora,
      );
      final okHoyNoche = await avisos.enviarReservaNueva(
        _reserva(DateTime(2026, 12, 29, 22)),
        ahora: ahora,
      );
      final okAyer = await avisos.enviarReservaNueva(
        _reserva(DateTime(2026, 12, 28, 20)),
        ahora: ahora,
      );

      expect(okHoyManana, isTrue);
      expect(okHoyNoche, isTrue);
      expect(okAyer, isTrue);
      expect(wa.mensajesHosteleria, isEmpty,
          reason: 'no debe enviarse ni encolarse nada en el grupo');
    });

    test('SÍ envía al grupo si la entrada es mañana', () async {
      final wa = _FakeWhatsappRepository();
      final avisos = HostelWhatsappAvisos(wa);

      final ok = await avisos.enviarReservaNueva(
        _reserva(DateTime(2026, 12, 30, 14)),
        ahora: ahora,
      );

      expect(ok, isTrue);
      expect(wa.mensajesHosteleria, hasLength(1));
      final msg = wa.mensajesHosteleria.single;
      expect(msg, contains('NUEVA RESERVA'));
      expect(msg, contains('05'));
      expect(msg, contains('Juan Pérez'));
      expect(msg, contains('30/12/2026'));
    });

    test('SÍ envía al grupo si la entrada es dentro de varios días', () async {
      final wa = _FakeWhatsappRepository();
      final avisos = HostelWhatsappAvisos(wa);

      final ok = await avisos.enviarReservaNueva(
        _reserva(DateTime(2027, 1, 10, 12)),
        ahora: ahora,
      );

      expect(ok, isTrue);
      expect(wa.mensajesHosteleria, hasLength(1));
      expect(wa.mensajesHosteleria.single, contains('10/01/2027'));
    });
  });
}
