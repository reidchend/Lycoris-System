/// Mensaje de cierre de turno para el grupo de WhatsApp de Hostelería.
///
/// Formato acordado con la administración: título, fecha, turno, operador,
/// habitaciones por estado (números separados por puntos) y cuentas por
/// pagar / por cobrar. Usa negrita simple de WhatsApp (`*...*`) y ortografía
/// correcta — sin fuentes "forzadas" (los caracteres Unicode deformaban las
/// palabras).
///
/// ```
/// 🏨 *CIERRE DE TURNO*
/// 📅 28/12/2026
/// ⏰ 5PM-7AM
/// 👤 *MANUEL VARGAS*
///
/// 🛏️ *HAB OCUPADAS:*
/// 3.10.11.13.14.15.16.17.31.32.35
/// ...
/// ```
library;

import 'vuelto_pago_models.dart';

/// Una cuenta pendiente del cierre: cliente (o grupo) y total adeudado.
class CuentaPendienteCierre {
  const CuentaPendienteCierre({required this.cliente, required this.total});

  final String cliente;
  final double total;
}

/// Datos de habitaciones y cuentas que el cierre recolecta al cerrarse.
class CierreHosteleriaDatos {
  const CierreHosteleriaDatos({
    this.habitaciones = const {},
    this.porPagar = const [],
    this.porCobrar = const [],
  });

  /// Estado operativo (`ocupada`, `libre`, `aseo`, `mantenimiento`) →
  /// números de habitación sin ceros a la izquierda y en orden numérico.
  final Map<String, List<String>> habitaciones;

  /// Deudas pendientes de estancias activas (se pagan al salir).
  final List<CuentaPendienteCierre> porPagar;

  /// Deudas pendientes de estancias cerradas o sin reserva activa (se
  /// cobran: ya se fueron los huéspedes).
  final List<CuentaPendienteCierre> porCobrar;
}

/// Texto del cierre de turno. [cobrosPorMetodo] es opcional: cantidades de
/// cobros del turno (sin montos, como la convención del grupo de
/// Hostelería) para el pie del mensaje.
String mensajeCierreTurnoWhatsapp({
  required DateTime apertura,
  required DateTime cierre,
  required String operador,
  required CierreHosteleriaDatos datos,
  List<({String nombre, double cantidad})> cobrosPorMetodo = const [],
}) {
  final sb = StringBuffer();
  String p(int v) => v.toString().padLeft(2, '0');

  sb.writeln('🏨 *CIERRE DE TURNO*');
  sb.writeln('📅 ${p(cierre.day)}/${p(cierre.month)}/${cierre.year}');
  // El turno se deduce de la hora de apertura, igual que el saludo.
  sb.writeln(apertura.hour < 12 ? '⏰ 7AM-5PM' : '⏰ 5PM-7AM');
  sb.writeln('👤 *${operador.trim().toUpperCase()}*');
  sb.writeln('');

  _seccionHabitaciones(sb, datos.habitaciones['ocupada'],
      '🛏️', 'HAB OCUPADAS');
  _seccionHabitaciones(sb, datos.habitaciones['libre'], '🆓', 'HAB LIBRES');
  _seccionHabitaciones(
      sb, datos.habitaciones['aseo'], '🧹', 'HAB EN ASEO');
  _seccionHabitaciones(sb, datos.habitaciones['mantenimiento'],
      '🔧', 'HAB EN MANTENIMIENTO');

  _seccionCuentas(sb, '💳', 'CUENTAS POR PAGAR', datos.porPagar);
  _seccionCuentas(sb, '💲', 'CUENTAS POR COBRAR', datos.porCobrar);

  // Las secciones de cuentas ya terminan en línea vacía: el pie va tras ella.
  final duracion = cierre.difference(apertura);
  sb.writeln(
      '⏱️ Duración: ${duracion.inHours}h ${duracion.inMinutes % 60}m');
  final cobros = cobrosPorMetodo
      .where((l) => l.cantidad > 0)
      .map((l) => '${l.nombre} x${fmtCantidadCierre(l.cantidad)}');
  if (cobros.isNotEmpty) {
    sb.writeln('💵 Cobros: ${cobros.join(' · ')}');
  }
  return sb.toString();
}

void _seccionHabitaciones(
  StringBuffer sb,
  List<String>? numeros,
  String emoji,
  String titulo,
) {
  sb.writeln('$emoji *$titulo:*');
  final lista = numeros ?? const <String>[];
  sb.writeln(lista.isEmpty ? 'Ninguna' : lista.join('.'));
  sb.writeln('');
}

void _seccionCuentas(
  StringBuffer sb,
  String emoji,
  String titulo,
  List<CuentaPendienteCierre> cuentas,
) {
  sb.writeln('$emoji *$titulo*');
  if (cuentas.isEmpty) {
    sb.writeln('Sin cuentas pendientes');
  } else {
    for (final c in cuentas) {
      sb.writeln('${c.cliente} ${fmtUsd(c.total)}\$');
    }
  }
  sb.writeln('');
}

/// Cantidad de cobros sin ceros sobrantes: 12 → `12`, 2.5 → `2.5`.
String fmtCantidadCierre(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  var s = v.toStringAsFixed(2);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s;
}
