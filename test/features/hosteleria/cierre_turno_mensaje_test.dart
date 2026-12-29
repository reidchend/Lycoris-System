import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/hostel_cierre_turno_mensaje.dart';

/// El formato acordado con administración para el cierre de turno en el
/// grupo de WhatsApp de Hostelería.
void main() {
  const datos = CierreHosteleriaDatos(
    habitaciones: {
      'ocupada': ['3', '10', '11', '13', '14', '15', '16', '17', '31', '32', '35'],
      'libre': ['2', '4', '5', '6', '7', '8', '9', '18', '19'],
      'aseo': ['12', '23'],
      'mantenimiento': ['23'],
    },
    porPagar: [
      CuentaPendienteCierre(cliente: 'Laida Hernández', total: 3.73),
      CuentaPendienteCierre(cliente: 'Natalia Velazquez', total: 8),
      CuentaPendienteCierre(cliente: 'Ramón Medina', total: 5),
      CuentaPendienteCierre(cliente: 'The same people', total: 135),
    ],
    porCobrar: [
      CuentaPendienteCierre(cliente: 'Baudillo Lopez', total: 30),
      CuentaPendienteCierre(cliente: 'CVG', total: 143.72),
    ],
  );

  test('cierre completo: encabezado, habitaciones y cuentas', () {
    final msg = mensajeCierreTurnoWhatsapp(
      apertura: DateTime(2026, 12, 28, 17, 0),
      cierre: DateTime(2026, 12, 29, 7, 0),
      operador: 'Manuel Vargas',
      datos: datos,
    );
    final lineas = msg.split('\n');
    expect(lineas[0], '🏨 *CIERRE DE TURNO*');
    expect(lineas[1], '📅 29/12/2026');
    expect(lineas[2], '⏰ 5PM-7AM');
    expect(lineas[3], '👤 *MANUEL VARGAS*');
    expect(lineas[4], '');
    // Habitaciones ocupadas
    expect(lineas[5], '🛏️ *HAB OCUPADAS:*');
    expect(lineas[6], '3.10.11.13.14.15.16.17.31.32.35');
    // Libres
    expect(lineas[8], '🆓 *HAB LIBRES:*');
    expect(lineas[9], '2.4.5.6.7.8.9.18.19');
    // Aseo
    expect(lineas[11], '🧹 *HAB EN ASEO:*');
    expect(lineas[12], '12.23');
    // Mantenimiento
    expect(lineas[14], '🔧 *HAB EN MANTENIMIENTO:*');
    expect(lineas[15], '23');
    // Cuentas por pagar
    expect(lineas[17], '💳 *CUENTAS POR PAGAR*');
    expect(lineas[18], 'Laida Hernández 3.73\$');
    expect(lineas[19], 'Natalia Velazquez 8\$');
    expect(lineas[20], 'Ramón Medina 5\$');
    expect(lineas[21], 'The same people 135\$');
    // Cuentas por cobrar
    expect(lineas[23], '💲 *CUENTAS POR COBRAR*');
    expect(lineas[24], 'Baudillo Lopez 30\$');
    expect(lineas[25], 'CVG 143.72\$');
    // Pie (tras la línea vacía que cierra las cuentas)
    expect(lineas[27], '⏱️ Duración: 14h 0m');
  });

  test('turno matutino deduce 7AM-5PM, operador en mayúsculas', () {
    final msg = mensajeCierreTurnoWhatsapp(
      apertura: DateTime(2026, 12, 28, 7, 5),
      cierre: DateTime(2026, 12, 28, 17, 0),
      operador: 'dervis',
      datos: const CierreHosteleriaDatos(),
    );
    final lineas = msg.split('\n');
    expect(lineas[1], '📅 28/12/2026');
    expect(lineas[2], '⏰ 7AM-5PM');
    expect(lineas[3], '👤 *DERVIS*');
    expect(msg, contains('⏱️ Duración: 9h 55m'));
  });

  test('secciones vacías muestran Ninguna / Sin cuentas pendientes', () {
    final msg = mensajeCierreTurnoWhatsapp(
      apertura: DateTime(2026, 6, 1, 7, 0),
      cierre: DateTime(2026, 6, 1, 17, 0),
      operador: 'Ana',
      datos: const CierreHosteleriaDatos(),
    );
    expect(msg, contains('Ninguna'));
    expect(msg, contains('Sin cuentas pendientes'));
    expect(msg, isNot(contains('💵 Cobros')));
  });

  test('cobros por método en el pie, sin montos y sin ceros', () {
    final msg = mensajeCierreTurnoWhatsapp(
      apertura: DateTime(2026, 6, 1, 7, 0),
      cierre: DateTime(2026, 6, 1, 17, 0),
      operador: 'Ana',
      datos: const CierreHosteleriaDatos(),
      cobrosPorMetodo: const [
        (nombre: 'Efectivo \$', cantidad: 12),
        (nombre: 'Pago Móvil Bs', cantidad: 8),
        (nombre: 'Punto de Venta Bs', cantidad: 0),
      ],
    );
    expect(msg, contains('💵 Cobros: Efectivo \$ x12 · Pago Móvil Bs x8'));
    expect(msg, isNot(contains('Punto de Venta')));
  });

  test('fmtCantidadCierre sin ceros sobrantes', () {
    expect(fmtCantidadCierre(12), '12');
    expect(fmtCantidadCierre(2.5), '2.5');
    expect(fmtCantidadCierre(2.50), '2.5');
    expect(fmtCantidadCierre(0.75), '0.75');
  });
}
