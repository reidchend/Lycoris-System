import 'dart:convert';

class MenuPedidoWeb {
  const MenuPedidoWeb({
    required this.id,
    required this.origen,
    this.mesaId,
    this.habitacionId,
    this.mesaNumero,
    this.habitacionNumero,
    required this.clienteNombre,
    required this.clienteTelefono,
    this.nota,
    required this.items,
    required this.totalUsd,
    this.tasaBcv,
    this.totalBs,
    required this.metodoPago,
    required this.pagoEstado,
    this.pagoRef,
    required this.estado,
    this.comandaId,
    this.createdAt,
  });

  final int id;
  final String origen; // mesa|habitacion|pickup
  final int? mesaId;
  final int? habitacionId;
  final String? mesaNumero;
  final String? habitacionNumero;
  final String clienteNombre;
  final String clienteTelefono;
  final String? nota;
  final List<Map<String, dynamic>> items;
  final double totalUsd;
  final double? tasaBcv;
  final double? totalBs;
  final String metodoPago; // pago_movil|binance|pv_caja
  final String pagoEstado; // pendiente|reportado|confirmado|rechazado
  final String? pagoRef;
  final String estado; // nuevo|aceptado|rechazado|cancelado
  final int? comandaId;
  final DateTime? createdAt;

  factory MenuPedidoWeb.fromMap(Map<String, dynamic> m) {
    final rawItems = m['items_json'];
    List<Map<String, dynamic>> items = const [];
    if (rawItems is List) {
      items = rawItems.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } else if (rawItems is String && rawItems.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawItems) as List?;
        if (decoded != null) {
          items = decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      } catch (_) {
        items = const [];
      }
    }
    return MenuPedidoWeb(
      id: (m['id'] as num).toInt(),
      origen: (m['origen'] ?? '').toString(),
      mesaId: (m['mesa_id'] as num?)?.toInt(),
      habitacionId: (m['habitacion_id'] as num?)?.toInt(),
      mesaNumero: m['mesa_numero']?.toString(),
      habitacionNumero: m['habitacion_numero']?.toString(),
      clienteNombre: (m['cliente_nombre'] ?? '').toString(),
      clienteTelefono: (m['cliente_telefono'] ?? '').toString(),
      nota: m['nota']?.toString(),
      items: items,
      totalUsd: (m['total_usd'] as num?)?.toDouble() ?? 0,
      tasaBcv: (m['tasa_bcv'] as num?)?.toDouble(),
      totalBs: (m['total_bs'] as num?)?.toDouble(),
      metodoPago: (m['metodo_pago'] ?? '').toString(),
      pagoEstado: (m['pago_estado'] ?? '').toString(),
      pagoRef: m['pago_ref']?.toString(),
      estado: (m['estado'] ?? '').toString(),
      comandaId: (m['comanda_id'] as num?)?.toInt(),
      createdAt: DateTime.tryParse((m['created_at'] ?? '').toString())?.toLocal(),
    );
  }

  String get origenLabel {
    switch (origen) {
      case 'mesa':
        return 'Mesa ${mesaNumero ?? mesaId ?? ''}'.trim();
      case 'habitacion':
        return 'Habitación ${habitacionNumero ?? habitacionId ?? ''}'.trim();
      default:
        return 'Pickup';
    }
  }

  String get metodoPagoLabel {
    switch (metodoPago) {
      case 'pago_movil':
        return 'Pago Móvil';
      case 'binance':
        return 'Binance Pay';
      case 'pv_caja':
        return 'PV / Caja';
      default:
        return metodoPago;
    }
  }

  String get estadoLabel {
    switch (estado) {
      case 'nuevo':
        return 'Nuevo';
      case 'aceptado':
        return 'Aceptado';
      case 'rechazado':
        return 'Rechazado';
      case 'cancelado':
        return 'Cancelado';
      default:
        return estado;
    }
  }

  String get pagoEstadoLabel {
    switch (pagoEstado) {
      case 'pendiente':
        return 'Pendiente';
      case 'reportado':
        return 'Reportado';
      case 'confirmado':
        return 'Confirmado';
      case 'rechazado':
        return 'Rechazado';
      default:
        return pagoEstado;
    }
  }

  bool get esNuevo => estado == 'nuevo';
}
