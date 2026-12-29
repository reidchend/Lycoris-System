import 'package:flutter/foundation.dart' show kIsWeb;

import '../../../core/models/pos_models.dart';
import 'pos_comanda_models.dart';
import 'pos_ventas_repository.dart';
import 'pos_repository.dart';
import 'printer_service.dart';
import 'ticket_escpos.dart';
import 'ticket_settings.dart';
import 'ticket_ubicacion_labels.dart';

/// Resultado de imprimir una comanda desde fuera de `ComandaScreen`.
typedef ResultadoImpresionComanda = ({
  /// El ticket llegó a la impresora (o se confirmó en la vista previa web).
  bool impreso,

  /// Se pudo marcar la comanda como impresa ("En cocina") en la base de datos.
  bool marcadaEnCocina,

  /// Mensaje de error para mostrar al usuario (si falló); `null` si todo salió
  /// bien o si el usuario canceló la vista previa web sin error.
  String? error,
});

/// Servicio para imprimir tickets de comanda desde cualquier pantalla
/// (por ejemplo, desde el panel de comandas activas del home del POS).
///
/// Replica exactamente lo que hace el botón "Imprimir comanda" dentro de
/// `ComandaScreen`:
/// 1. Resuelve la mesa y la habitación reales por su ID (nunca imprime el ID
///    interno como si fuera el número de habitación).
/// 2. Imprime con rótulo `COCINA - PARA COCINA` y el mismo formato de ítems.
/// 3. Marca la comanda como impresa (`marcarComandaImpresa` → pasa a "En
///    cocina" y deja de salir en ámbar como "Por imprimir").
/// 4. Devuelve el resultado/error para que la UI muestre las mismas
///    notificaciones que en la vista de comanda.
class PosTicketService {
  PosTicketService(
    this._repo,
    this._posRepo, {
    bool Function()? esNativo,
    bool Function()? esWeb,
    Future<void> Function(String dispositivo, List<int> bytes)? imprimirNativo,
  })  : _esNativo = esNativo ?? (() => puedeImprimirNativo),
        _esWeb = esWeb ?? (() => kIsWeb),
        _imprimirNativo = imprimirNativo ?? imprimirTicketNativo;

  final PosVentasRepository _repo;
  final PosRepository _posRepo;
  final bool Function() _esNativo;
  final bool Function() _esWeb;
  final Future<void> Function(String dispositivo, List<int> bytes)
      _imprimirNativo;

  Future<ResultadoImpresionComanda> imprimirComanda({
    required int comandaId,
    double tasa = 0,
    required String cajeroNombre,
    Future<bool> Function(List<String> lineas)? imprimirWeb,
  }) async {
    PosComanda? comanda;
    try {
      comanda = await _repo.getComanda(comandaId);
    } catch (e) {
      return (
        impreso: false,
        marcadaEnCocina: false,
        error: 'No se pudo leer la comanda:\n$e',
      );
    }
    if (comanda == null) {
      return (
        impreso: false,
        marcadaEnCocina: false,
        error: 'La comanda #$comandaId ya no está abierta '
            '(puede que ya se haya cobrado o anulado).',
      );
    }

    final items = ComandaItem.listFromJson(comanda.itemsJson);
    if (items.isEmpty) {
      return (
        impreso: false,
        marcadaEnCocina: false,
        error: 'La comanda no tiene productos para imprimir.',
      );
    }

    final ticketItems = [for (final i in items) ticketItemDesdeComandaItem(i)];
    // Mismo cálculo de `_total` que usa ComandaScreen (suma de subtotales).
    final total = items.fold<double>(0, (s, i) => s + i.subtotal);
    final tasaValor = tasa > 0 ? tasa : null;

    // Resolver ubicación real (numero de mesa / numero de habitación), igual
    // que en ComandaScreen. Si una consulta auxiliar falla, se sigue imprimiendo
    // con el fallback disponible para no bloquear la comanda.
    PosMesa? mesaObj;
    if (comanda.mesaId != null) {
      try {
        mesaObj = await _posRepo.getMesaById(comanda.mesaId!);
      } catch (_) {
        mesaObj = null;
      }
    }
    final mesaLabel = mesaTicketLabel(mesaObj, mesaIdFallback: comanda.mesaId);

    Habitacion? habObj;
    if (comanda.habitacionId != null) {
      try {
        habObj = await _posRepo.getHabitacionById(comanda.habitacionId!);
      } catch (_) {
        habObj = null;
      }
    }
    final habitacionLabel = habitacionTicketLabel(
      habitacionesTexto: comanda.habitaciones,
      habitacion: habObj,
      habitacionIdFallback: comanda.habitacionId,
    );

    final header = await cargarMembrete(_posRepo);
    final correlativo = await _repo.siguienteCorrelativo();

    final lineas = construirTicketPreview(
      items: ticketItems,
      total: total,
      comandaId: comandaId,
      correlativo: correlativo,
      correccionDe: null,
      tasa: tasaValor,
      cajero: cajeroNombre,
      mesa: mesaLabel,
      habitacion: habitacionLabel,
      cliente: null,
      header: header,
      esCopiaCliente: false,
      esComandaCocina: true,
    );

    bool impreso = false;
    if (_esNativo()) {
      final bytes = construirTicketEscpos(
        items: ticketItems,
        total: total,
        comandaId: comandaId,
        correlativo: correlativo,
        correccionDe: null,
        tasa: tasaValor,
        cajero: cajeroNombre,
        mesa: mesaLabel,
        habitacion: habitacionLabel,
        cliente: null,
        header: header,
        esCopiaCliente: false,
        esComandaCocina: true,
      );
      final dispositivo = await getPrinterDevice(_posRepo);
      try {
        await _imprimirNativo(dispositivo ?? '', bytes);
        impreso = true;
      } catch (e) {
        return (
          impreso: false,
          marcadaEnCocina: false,
          error: 'Error de impresión:\n$e',
        );
      }
    } else if (imprimirWeb != null) {
      // Vista previa + diálogo del navegador. Igual que en ComandaScreen, solo
      // cuenta como impresión real si estamos en web (en Android nativo
      // printHtml es no-op y no debe marcarse "En cocina").
      try {
        final imp = await imprimirWeb(lineas);
        impreso = _esWeb() && imp;
      } catch (e) {
        return (
          impreso: false,
          marcadaEnCocina: false,
          error: 'Error de impresión:\n$e',
        );
      }
    }

    if (!impreso || comandaId <= 0) {
      return (impreso: impreso, marcadaEnCocina: false, error: null);
    }

    // Igual que ComandaScreen._imprimirComanda: marca "En cocina" para todas
    // las terminales para que el home deje de resaltarla como pendiente.
    final marcada = await _repo.marcarComandaImpresa(comandaId);
    return (impreso: true, marcadaEnCocina: marcada, error: null);
  }
}
