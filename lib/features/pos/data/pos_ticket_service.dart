import 'dart:async';

import 'package:flutter/material.dart';

import 'pos_comanda_models.dart';
import 'pos_ventas_repository.dart';
import 'pos_repository.dart';
import 'printer_service.dart';
import 'ticket_escpos.dart';
import 'ticket_settings.dart';

/// Servicio para imprimir tickets de comanda desde cualquier pantalla
/// (por ejemplo, desde el panel de comandas activas del home del POS).
///
/// Encapsula la lógica de impresión compartida entre `ComandaScreen` y
/// otros puntos de entrada, evitando duplicar código.
class PosTicketService {
  PosTicketService(this._repo, this._posRepo);

  final PosVentasRepository _repo;
  final PosRepository _posRepo;

  /// Imprime una comanda existente como ticket para cocina.
  ///
  /// - [comandaId]: ID de la comanda en `pos_comandas`.
  /// - [tasa]: tasa de cambio USD->Bs (0 si no aplica).
  /// - [cajeroNombre]: nombre del cajero para el ticket.
  /// - [imprimirWeb]: callback opcional para imprimir en web (vista previa).
  ///   Si se omite, en web no se imprime nada.
  /// Retorna `true` si el ticket se envió a imprimir correctamente.
  Future<bool> imprimirComanda({
    required int comandaId,
    double tasa = 0,
    required String cajeroNombre,
    Future<bool> Function(List<String> lineas)? imprimirWeb,
  }) async {
    final comanda = await _repo.getComanda(comandaId);
    if (comanda == null) return false;

    final items = ComandaItem.listFromJson(comanda.itemsJson);
    final ticketItems = items.map((i) => (
      cantidad: i.cantidad,
      nombre: i.nombre,
      precio: i.precio,
      contornos: [
        for (final c in i.contornos)
          c.cantidad > 1 ? '${c.cantidad}x ${c.nombre}' : c.nombre,
      ],
      cuenta: i.cuenta,
      cuentaNombre: i.cuentaNombre,
    )).toList();

    final total = comanda.total;
    final header = await cargarMembrete(_posRepo);
    final correlativo = await _repo.siguienteCorrelativo();

    final lineas = construirTicketPreview(
      items: ticketItems,
      total: total,
      comandaId: comandaId,
      correlativo: correlativo,
      correccionDe: null,
      tasa: tasa > 0 ? tasa : null,
      cajero: cajeroNombre,
      mesa: comanda.mesaId != null ? 'Mesa ${comanda.mesaId}' : '',
      habitacion:
          comanda.habitacionId != null ? 'Hab ${comanda.habitacionId}' : '',
      cliente: comanda.habitaciones,
      header: header,
      esCopiaCliente: false,
      esComandaCocina: true,
    );

    if (puedeImprimirNativo) {
      final bytes = construirTicketEscpos(
        items: ticketItems,
        total: total,
        comandaId: comandaId,
        correlativo: correlativo,
        correccionDe: null,
        tasa: tasa > 0 ? tasa : null,
        cajero: cajeroNombre,
        mesa: comanda.mesaId != null ? 'Mesa ${comanda.mesaId}' : '',
        habitacion:
            comanda.habitacionId != null ? 'Hab ${comanda.habitacionId}' : '',
        cliente: comanda.habitaciones,
        header: header,
        esCopiaCliente: false,
        esComandaCocina: true,
      );
      final dispositivo = await getPrinterDevice(_posRepo);
      try {
        await imprimirTicketNativo(dispositivo ?? '', bytes);
        return true;
      } catch (e) {
        debugPrint('[pos_ticket] error imprimiendo: $e');
        return false;
      }
    }

    // Web: usar callback proporcionado por el llamador (tiene el context).
    if (imprimirWeb != null) {
      return await imprimirWeb(lineas);
    }

    return false;
  }
}
