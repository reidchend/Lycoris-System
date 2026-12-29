/// Mensaje de apertura de turno para el grupo de WhatsApp de Hostelería.
///
/// ```
/// *BUENAS TARDES*
/// 28/12/2026
/// *DERVIS*
/// 5PM-7AM
/// *TASA: 949,22bs*
/// ```
library;

import 'vuelto_pago_models.dart';

/// Saludo al abrir turno: despedida según la hora, fecha, operador en
/// mayúsculas, horario del turno y tasa de cambio vigente.
///
/// El turno se deduce de la hora de apertura: antes del mediodía es el de
/// 7AM-5PM; a partir del mediodía, el de 5PM-7AM. La línea de tasa se omite
/// cuando no hay tasa configurada (0).
String mensajeAperturaTurnoWhatsapp({
  required DateTime apertura,
  required String operador,
  double tasa = 0,
}) {
  final hora = apertura.hour;
  final saludo = hora < 12
      ? 'BUENOS DIAS'
      : hora < 18
          ? 'BUENAS TARDES'
          : 'BUENAS NOCHES';
  final turno = hora < 12 ? '7AM-5PM' : '5PM-7AM';
  final nombre = operador.trim().toUpperCase();
  String p(int v) => v.toString().padLeft(2, '0');
  final sb = StringBuffer();
  sb.writeln('*$saludo*');
  sb.writeln('${p(apertura.day)}/${p(apertura.month)}/${apertura.year}');
  sb.writeln('*$nombre*');
  sb.writeln(turno);
  if (tasa > 0) {
    sb.writeln('*TASA: ${fmtBs(tasa)}bs*');
  }
  return sb.toString();
}
