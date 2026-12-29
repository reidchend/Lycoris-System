/// Etiquetas de ubicación y conversión de ítems para el ticket de cocina.
///
/// Compartido por `ComandaScreen` (botón "Imprimir comanda" de adentro) y por
/// `PosTicketService` (botón de imprimir del panel de comandas activas del
/// home), para que ambos impriman exactamente la misma mesa y habitación.
library;

import '../../../core/models/pos_models.dart';
import 'pos_comanda_models.dart';
import 'ticket_escpos.dart';

/// Port de `_mesa_ticket_label` (comanda_view.py:959). Nunca vacío cuando
/// hay mesa: si no hay número ni nombre se usa el id, para que el ticket
/// siempre identifique la ubicación.
///
/// Si [m] es `null` (no se pudo cargar la fila de `pos_mesas`) y se provee
/// [mesaIdFallback], devuelve `'$mesaIdFallback'` en vez de vacío.
String mesaTicketLabel(PosMesa? m, {int? mesaIdFallback}) {
  if (m == null) return mesaIdFallback != null ? '$mesaIdFallback' : '';
  final numero = m.numero.trim();
  final nombre = m.nombre?.trim() ?? '';
  final redundante = nombre.isEmpty ||
      nombre.toLowerCase() == numero.toLowerCase() ||
      nombre.toLowerCase() == 'mesa ${numero.toLowerCase()}';
  if (!redundante) {
    return numero.isEmpty ? nombre : '$numero - $nombre';
  }
  return numero.isEmpty ? '#${m.id}' : numero;
}

/// Port de `_habitacion_ticket_label` (comanda_view.py:968).
///
/// - Si [habitacionesTexto] trae habitaciones reales (`'101, 103'`), usa esa
///   lista. `'Particular'` NO es una habitación y se ignora.
/// - Si no, usa [habitacion] con su **número real** (`h.numero`), tipo y piso
///   (nunca el `id` interno de la base de datos).
/// - Si [habitacion] no pudo cargarse y se pasó [habitacionIdFallback], usa el
///   id como último recurso para no dejar el ticket sin referencia.
String habitacionTicketLabel({
  String? habitacionesTexto,
  Habitacion? habitacion,
  int? habitacionIdFallback,
}) {
  final txt = habitacionesTexto?.trim() ?? '';
  if (txt.isNotEmpty && txt.toLowerCase() != 'particular') return txt;

  final h = habitacion;
  if (h == null) {
    return habitacionIdFallback != null ? '$habitacionIdFallback' : '';
  }
  var etiqueta = h.numero.toString();
  if (h.tipo != null && h.tipo!.isNotEmpty) {
    etiqueta = '${h.tipo!} $etiqueta'.trim();
  }
  if (h.piso != null && h.piso!.isNotEmpty) {
    etiqueta = '$etiqueta - Piso ${h.piso}';
  }
  return etiqueta;
}

/// Convierte un [ComandaItem] al formato de ticket con contornos formateados.
TicketItem ticketItemDesdeComandaItem(ComandaItem item) {
  return (
    cantidad: item.cantidad,
    nombre: item.nombre,
    precio: item.precio,
    contornos: [
      for (final c in item.contornos)
        c.cantidad > 1 ? '${c.cantidad}x ${c.nombre}' : c.nombre,
    ],
    cuenta: item.cuenta,
    cuentaNombre: item.cuentaNombre,
  );
}
