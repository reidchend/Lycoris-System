import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/hosteleria_models.dart';
import '../../../core/models/pos_cierre_models.dart';
import '../../whatsapp/data/whatsapp_providers.dart';
import '../../whatsapp/data/whatsapp_repository.dart';
import 'hostel_apertura_turno_mensaje.dart';
import 'hostel_cierre_turno_mensaje.dart';
import 'hostel_reporte_cierre_texto.dart';
import 'hostel_whatsapp_vendidos_mensaje.dart';

/// Avisos automáticos de Hostelería al tercer grupo del bot de WhatsApp.
///
/// Envía el cierre de turno y las reservaciones nuevas cuya entrada es de
/// mañana en adelante (nunca con entrada el mismo día), sin tocar los grupos
/// general ni de reportes del POS. Si el bot no responde, el repositorio de
/// WhatsApp encola el mensaje en `whatsapp_queue` para reintentar.
class HostelWhatsappAvisos {
  HostelWhatsappAvisos(this._wa);

  final WhatsappRepository _wa;

  /// Cierre de turno al grupo de Hostelería en el formato acordado con
  /// administración: habitaciones por estado y cuentas por pagar/cobrar.
  /// Si no se lograron recolectar los datos, cae al texto clásico.
  Future<bool> enviarCierreTurno(
    CierreCaja cierre, {
    CierreHosteleriaDatos? datos,
  }) {
    if (datos == null) {
      return _wa.enviarHosteleria(hostelReporteCierreTexto(cierre));
    }
    final apertura =
        DateTime.tryParse(cierre.abiertaEn)?.toLocal() ?? DateTime.now();
    final momentoCierre =
        DateTime.tryParse(cierre.cerradaEn)?.toLocal() ?? DateTime.now();
    final operador = cierre.cerradoPorNombre.trim().isNotEmpty
        ? cierre.cerradoPorNombre
        : cierre.usuarioNombre;
    return _wa.enviarHosteleria(mensajeCierreTurnoWhatsapp(
      apertura: apertura,
      cierre: momentoCierre,
      operador: operador,
      datos: datos,
      cobrosPorMetodo: [
        for (final l in cierre.reporteSimple.lineas)
          (nombre: l.nombre, cantidad: l.cantidad.toDouble()),
      ],
    ));
  }

  /// Envía el aviso `🏨 NUEVA RESERVA` al grupo de Hostelería SOLO si la fecha
  /// de entrada es de mañana en adelante.
  ///
  /// Si la entrada es hoy (cualquier hora) o una fecha pasada, no envía ni
  /// encola nada y retorna `true` (no queda mensaje pendiente).
  Future<bool> enviarReservaNueva(
    HostelReserva reserva, {
    DateTime? ahora,
  }) {
    if (!esReservaFuturaParaWhatsapp(reserva, ahora: ahora)) {
      return Future.value(true);
    }
    return _wa.enviarHosteleria(mensajeNuevaReservaWhatsapp(reserva));
  }

  /// Aviso de habitación vendida por check-in (grupo dedicado).
  ///
  /// No envía ni encola el aviso cuando la estancia queda cubierta únicamente
  /// por el anticipo de la reserva (`cancelado con anticipo de reserva`),
  /// porque ese pago ya fue avisado con `*Reservación*`. Si en el check-in se
  /// cobra algo adicional, el aviso se envía normalmente.
  Future<bool> enviarCheckinVendido(VentaHabitacionDatos datos) {
    if (esCheckinCubiertoSoloPorAnticipo(datos)) {
      return Future.value(true);
    }
    return _wa.enviarHabitacionVendida(mensajeCheckinVendido(datos));
  }

  /// Aviso de reservación pagada (grupo dedicado de habitaciones vendidas).
  Future<bool> enviarReservaPagada(VentaHabitacionDatos datos) =>
      _wa.enviarHabitacionVendida(mensajeReservaPagada(datos));

  /// Aviso de renovación de estancia al grupo de habitaciones vendidas.
  Future<bool> enviarRenovacionEstancia(RenovacionEstanciaDatos datos) =>
      _wa.enviarHabitacionVendida(mensajeRenovacionEstancia(datos));

  /// Saludo al abrir turno (grupo de Hostelería).
  Future<bool> enviarAperturaTurno({
    required DateTime apertura,
    required String operador,
    double tasa = 0,
  }) =>
      _wa.enviarHosteleria(mensajeAperturaTurnoWhatsapp(
        apertura: apertura,
        operador: operador,
        tasa: tasa,
      ));

  /// Envía el libro diario de huéspedes al grupo de Hostelería.
  /// Devuelve `true` si se envió directamente, `false` si se encoló.
  Future<bool> enviarReporteDiario(String contenido, {String? caption}) {
    return _wa.enviarHosteleriaDocumento(
      fileName: 'libro_huespedes_${DateTime.now().year}_${DateTime.now().month.toString().padLeft(2, '0')}_${DateTime.now().day.toString().padLeft(2, '0')}.txt',
      content: contenido,
      caption: caption ?? '📋 *Libro de huéspedes - INMV*',
    );
  }
}

/// Regla del aviso de reservaciones de WhatsApp (grupo de Hostelería):
/// - Entrada HOY (mismo día calendario, a cualquier hora): NO se envía.
/// - Entrada MAÑANA o cualquier día posterior: SÍ se envía al grupo.
/// - Entrada en fechas pasadas: NO se envía.
///
/// Compara solo año/mes/día, ignorando la hora.
bool esReservaFuturaParaWhatsapp(HostelReserva reserva, {DateTime? ahora}) {
  final ref = ahora ?? DateTime.now();
  final hoy = DateTime(ref.year, ref.month, ref.day);
  final ingreso = DateTime(
    reserva.fechaIngreso.year,
    reserva.fechaIngreso.month,
    reserva.fechaIngreso.day,
  );
  return ingreso.isAfter(hoy);
}

/// Texto del aviso por una reserva nueva (sin ocupar la habitación).
String mensajeNuevaReservaWhatsapp(HostelReserva r) {
  final sb = StringBuffer();
  sb.writeln('🏨 *NUEVA RESERVA · HOSTELERÍA*');
  sb.writeln('🚪 Habitación: ${r.habitacionNumero ?? '#${r.habitacionId}'}');
  sb.writeln('👤 Titular: ${(r.huespedNombre ?? '').trim().isEmpty ? '—' : r.huespedNombre}');
  sb.writeln('📅 Ingreso: ${_fecha(r.fechaIngreso)}');
  sb.writeln('📅 Salida: ${_fecha(r.fechaSalida)}');
  sb.writeln('🕒 Modalidad: ${r.modalidad.label}');
  if (r.esPorHoras && r.bloqueHoras != null) {
    sb.writeln('⏱️ Bloque: ${r.bloqueHoras} h');
  }
  if (r.personasAlojadas != null) {
    sb.writeln('👥 Personas: ${r.personasAlojadas}');
  }
  final grupo = (r.grupoNombre ?? '').trim();
  if (grupo.isNotEmpty) sb.writeln('🏷️ Grupo: $grupo');
  final notas = (r.notas ?? '').trim();
  if (notas.isNotEmpty) sb.writeln('📝 Notas: $notas');
  sb.writeln('');
  sb.writeln('_Lycoris Hostelería_');
  return sb.toString();
}

String _fecha(DateTime d) {
  String p(int v) => v.toString().padLeft(2, '0');
  return '${p(d.day)}/${p(d.month)}/${d.year}';
}

/// Null cuando WhatsApp no está configurado (sin BD o sin bot).
final hostelWhatsappAvisosProvider = Provider<HostelWhatsappAvisos?>((ref) {
  final wa = ref.watch(whatsappRepoProvider);
  return wa == null ? null : HostelWhatsappAvisos(wa);
});
