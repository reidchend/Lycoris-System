import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/hostel_whatsapp_vendidos_mensaje.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/vuelto_pago_models.dart';

/// Los ejemplos son los acordados con administración para el grupo de
/// habitaciones vendidas de WhatsApp.
void main() {
  group('fmtUsd / fmtBs', () {
    test('USD sin ceros sobrantes', () {
      expect(fmtUsd(35), '35');
      expect(fmtUsd(3.5), '3.5');
      expect(fmtUsd(1.29), '1.29');
      expect(fmtUsd(1.20), '1.2');
    });

    test('Bs con punto de miles y coma decimal', () {
      expect(fmtBs(33251.69), '33.251,69');
      expect(fmtBs(3300), '3.300');
      expect(fmtBs(14250.73), '14.250,73');
      expect(fmtBs(14240), '14.240');
    });
  });

  group('mensajeCheckinVendido', () {
    test('pago móvil con todos los datos capturados', () {
      final msg = mensajeCheckinVendido(VentaHabitacionDatos(
        habitacionNumero: '20',
        costoHabitacion: 35,
        lineas: [
          LineaPago(
            metodo: MetodoPago.pagoMovilBs,
            montoUsd: 35,
            montoOriginal: 33251.69,
            moneda: PagoMoneda.bs,
            datos: {
              'referencia': '1538',
              'telefono': '91',
              'cedula': 'V-12.345.678',
            },
          ),
        ],
      ));
      expect(
        msg,
        'Hab20 35\$ cancelado por pago móvil (33.251,69bs) '
        'Ref 1538 TLF 91 CI V-12.345.678',
      );
    });

    test('OP por punto de venta sin referencia', () {
      final msg = mensajeCheckinVendido(VentaHabitacionDatos(
        habitacionNumero: '07',
        esOp: true,
        costoHabitacion: 15,
        lineas: [
          LineaPago(
            metodo: MetodoPago.puntoVentaBs,
            montoUsd: 15,
            montoOriginal: 14250.73,
            moneda: PagoMoneda.bs,
          ),
        ],
      ));
      expect(
        msg,
        'Hab07 *OP* 15\$ cancelado por punto de venta (14.250,73bs)',
      );
    });

    test('efectivo en divisas con vuelto mixto (caja chica + compra de divisa)',
        () {
      final msg = mensajeCheckinVendido(VentaHabitacionDatos(
        habitacionNumero: '33',
        costoHabitacion: 60,
        lineas: [
          LineaPago(
            metodo: MetodoPago.efectivo,
            montoUsd: 100,
            montoOriginal: 100,
            moneda: PagoMoneda.usd,
          ),
        ],
        vuelto: const VueltoEntregado(
          divisasUsd: 40,
          fuenteDivisas: FuenteVuelto.cajaChica,
          bolivaresBs: 3300,
          fuenteBs: FuenteVuelto.cajaChica,
          tasa: 942.857,
        ),
      ));
      expect(msg.split('\n'), [
        'Hab33 60\$ cancelado con 100\$ divisas',
        'Se entrego vuelto 40\$ divisas *caja chica* + 3.5\$ efectivo '
            'bolivares (3.300Bs) *caja chica compra de divisa*',
      ]);
    });

    test('sin cobro queda pendiente por cancelar', () {
      final msg = mensajeCheckinVendido(VentaHabitacionDatos(
        habitacionNumero: '11',
        costoHabitacion: 35,
      ));
      expect(msg, 'Hab11 35\$ PENDIENTE POR CANCELAR');
    });

    test('cancelado con saldo a favor', () {
      final msg = mensajeCheckinVendido(VentaHabitacionDatos(
        habitacionNumero: '11',
        costoHabitacion: 20,
        saldoAFavorUsado: 20,
      ));
      expect(msg, 'Hab11 20\$ cancelado con saldo a favor (20\$)');
    });

    test('cancelado con anticipo de reserva (reserva paga)', () {
      final msg = mensajeCheckinVendido(VentaHabitacionDatos(
        habitacionNumero: '05',
        costoHabitacion: 35,
        anticipoAplicado: 35,
      ));
      expect(msg, 'Hab05 35\$ cancelado con anticipo de reserva (35\$)');
    });

    test('adicionales muestran el TOTAL A CANCELAR', () {
      final msg = mensajeCheckinVendido(VentaHabitacionDatos(
        habitacionNumero: '28',
        costoHabitacion: 40,
        entradaAnticipada: 5,
        colchonAdicional: 3,
        lineas: [
          LineaPago(
            metodo: MetodoPago.pagoMovilBs,
            montoUsd: 48,
            montoOriginal: 46464,
            moneda: PagoMoneda.bs,
            datos: {'referencia': '5794', 'telefono': '02'},
          ),
        ],
      ));
      final lineas = msg.split('\n');
      expect(lineas[0],
          'Hab28 40\$ + entrada anticipada 5\$ + colchón adicional 3\$');
      expect(lineas[1],
          'TOTAL A CANCELAR 48\$ cancelado por pago móvil (46.464bs) Ref 5794 TLF 02');
    });

    test('varios métodos de pago se listan juntos', () {
      final msg = mensajeCheckinVendido(VentaHabitacionDatos(
        habitacionNumero: '09',
        costoHabitacion: 40,
        lineas: [
          LineaPago(
            metodo: MetodoPago.efectivo,
            montoUsd: 20,
            montoOriginal: 20,
            moneda: PagoMoneda.usd,
          ),
          LineaPago(
            metodo: MetodoPago.pagoMovilBs,
            montoUsd: 20,
            montoOriginal: 18857.14,
            moneda: PagoMoneda.bs,
            datos: {'referencia': '77', 'telefono': '4'},
          ),
        ],
      ));
      expect(
        msg,
        'Hab09 40\$ cancelado con 20\$ divisas + pago móvil (18.857,14bs) Ref 77 TLF 4',
      );
    });
  });

  group('mensajeReservaPagada', () {
    test('reservación pagada sin número de habitación', () {
      final msg = mensajeReservaPagada(VentaHabitacionDatos(
        tipoHabitacion: 'matrimonial',
        titularNombre: 'Yusbelis Velázquez',
        costoHabitacion: 35,
        lineas: [
          LineaPago(
            metodo: MetodoPago.pagoMovilBs,
            montoUsd: 35,
            montoOriginal: 33222.70,
            moneda: PagoMoneda.bs,
            datos: {'referencia': '3147', 'telefono': '93'},
          ),
        ],
      ));
      expect(msg.split('\n'), [
        '*Reservación*',
        'A nombre de Yusbelis Velázquez una habitación matrimonial 35\$ '
            'cancelado por pago móvil (33.222,70bs) Ref 3147 TLF 93',
      ]);
    });

    test('reservación OP pagada', () {
      final msg = mensajeReservaPagada(VentaHabitacionDatos(
        esOp: true,
        tipoHabitacion: 'sencilla',
        titularNombre: 'Juan Pérez',
        costoHabitacion: 15,
        lineas: [
          LineaPago(
            metodo: MetodoPago.pagoMovilBs,
            montoUsd: 15,
            montoOriginal: 14240,
            moneda: PagoMoneda.bs,
            datos: {'referencia': '3822', 'telefono': '43'},
          ),
        ],
      ));
      expect(
        msg.split('\n')[1],
        'A nombre de Juan Pérez una habitación sencilla 15\$ cancelado '
        'por pago móvil (14.240bs) Ref 3822 TLF 43',
      );
    });
  });

  group('vuelto', () {
    test('notasDeVuelto en texto plano para auditoría', () {
      const v = VueltoEntregado(
        divisasUsd: 40,
        fuenteDivisas: FuenteVuelto.cajaChica,
        bolivaresBs: 3300,
        fuenteBs: FuenteVuelto.cajaChica,
        tasa: 942.857,
      );
      expect(v.notasDeVuelto(), startsWith('Vuelto: '));
      expect(v.notasDeVuelto(), contains('caja chica'));
      expect(v.notasDeVuelto(), contains('compra de divisa'));
      expect(v.notasDeVuelto(), isNot(contains('*')));
    });

    test('solo divisas no marca compra de divisa', () {
      const v = VueltoEntregado(
        divisasUsd: 65,
        fuenteDivisas: FuenteVuelto.ventas,
      );
      expect(v.textoVuelto(), '65\$ divisas ventas');
      expect(v.textoVuelto(), isNot(contains('compra de divisa')));
    });
  });
}
