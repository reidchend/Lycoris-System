import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/data/postgres_service.dart';
import 'package:control_entradas_salidas/core/data/sql_session.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_whatsapp_avisos.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_whatsapp_vendidos_mensaje.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';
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

  final List<String> mensajesVendidas = [];
  final List<String> mensajesHosteleria = [];

  @override
  Future<bool> enviarHabitacionVendida(String mensaje) async {
    mensajesVendidas.add(mensaje);
    return true;
  }

  @override
  Future<bool> enviarHosteleria(String mensaje) async {
    mensajesHosteleria.add(mensaje);
    return true;
  }
}

LineaPago _pagoMovil(double usd) => LineaPago(
      metodo: MetodoPago.pagoMovilBs,
      montoUsd: usd,
      montoOriginal: usd * 950,
      moneda: PagoMoneda.bs,
      datos: const {'referencia': '1234'},
    );

void main() {
  group('esCheckinCubiertoSoloPorAnticipo', () {
    test('es true cuando todo lo cubre el anticipo de la reserva', () {
      const d = VentaHabitacionDatos(
        habitacionNumero: '05',
        costoHabitacion: 35,
        anticipoAplicado: 35,
      );
      expect(esCheckinCubiertoSoloPorAnticipo(d), isTrue);
      expect(mensajeCheckinVendido(d),
          r'Hab05 35$ cancelado con anticipo de reserva (35$)');
    });

    test('es false en check-in directo sin anticipo de reserva', () {
      final d = VentaHabitacionDatos(
        habitacionNumero: '05',
        costoHabitacion: 35,
        lineas: [_pagoMovil(35)],
      );
      expect(esCheckinCubiertoSoloPorAnticipo(d), isFalse);
    });

    test('es false si además pagan algo adicional en el check-in', () {
      // Abonó 20$ al reservar y paga 15$ al llegar (o colchón extra).
      final d = VentaHabitacionDatos(
        habitacionNumero: '05',
        costoHabitacion: 35,
        anticipoAplicado: 20,
        lineas: [_pagoMovil(15)],
      );
      expect(esCheckinCubiertoSoloPorAnticipo(d), isFalse);
    });

    test('es false si cubre con saldo a favor además del anticipo', () {
      const d = VentaHabitacionDatos(
        habitacionNumero: '05',
        costoHabitacion: 40,
        anticipoAplicado: 30,
        saldoAFavorUsado: 10,
      );
      expect(esCheckinCubiertoSoloPorAnticipo(d), isFalse);
    });
  });

  group('HostelWhatsappAvisos.enviarCheckinVendido', () {
    test('NO envía el mensaje "cancelado con anticipo de reserva"', () async {
      final wa = _FakeWhatsappRepository();
      final avisos = HostelWhatsappAvisos(wa);

      final ok = await avisos.enviarCheckinVendido(
        const VentaHabitacionDatos(
          habitacionNumero: '05',
          costoHabitacion: 35,
          anticipoAplicado: 35,
        ),
      );

      expect(ok, isTrue);
      expect(wa.mensajesVendidas, isEmpty);
    });

    test('SÍ envía check-in directo normal (pago en caja)', () async {
      final wa = _FakeWhatsappRepository();
      final avisos = HostelWhatsappAvisos(wa);

      final ok = await avisos.enviarCheckinVendido(
        VentaHabitacionDatos(
          habitacionNumero: '07',
          costoHabitacion: 35,
          lineas: [_pagoMovil(35)],
        ),
      );

      expect(ok, isTrue);
      expect(wa.mensajesVendidas, hasLength(1));
      expect(wa.mensajesVendidas.single, startsWith('Hab07 35\$'));
    });

    test('SÍ envía check-in con anticipo parcial + pago del resto', () async {
      final wa = _FakeWhatsappRepository();
      final avisos = HostelWhatsappAvisos(wa);

      final ok = await avisos.enviarCheckinVendido(
        VentaHabitacionDatos(
          habitacionNumero: '05',
          costoHabitacion: 35,
          anticipoAplicado: 20,
          lineas: [_pagoMovil(15)],
        ),
      );

      expect(ok, isTrue);
      expect(wa.mensajesVendidas, hasLength(1));
      expect(wa.mensajesVendidas.single, contains('pago móvil'));
    });

    test('NO afecta el mensaje *Reservación* cuando la reserva es paga',
        () async {
      final wa = _FakeWhatsappRepository();
      final avisos = HostelWhatsappAvisos(wa);

      final ok = await avisos.enviarReservaPagada(
        VentaHabitacionDatos(
          tipoHabitacion: 'matrimonial',
          titularNombre: 'Yusbelis Velázquez',
          costoHabitacion: 35,
          lineas: [_pagoMovil(35)],
        ),
      );

      expect(ok, isTrue);
      expect(wa.mensajesVendidas, hasLength(1));
      expect(wa.mensajesVendidas.single, startsWith('*Reservación*'));
    });
  });
}
