import 'package:flutter/material.dart';

import '../../../../core/models/pos_models.dart';
import 'estado_card.dart';

const _disponibleColor = Color(0xFF26A69A);
const _ocupadaColor = Color(0xFFEF5350);
const _cuentasPendientesColor = Color(0xFFFFA000); // ámbar para cuentas pendientes

/// Card de habitación (diseño mejorado sobre `HabitacionesView._build_card`):
/// número en círculo con glow, badge Ocupada/Disponible y piso/tipo.
class HabitacionCard extends StatelessWidget {
  const HabitacionCard({
    super.key,
    required this.habitacion,
    required this.ocupada,
    this.onTap,
    this.tieneCuentasPendientes = false,
  });

  final Habitacion habitacion;
  final bool ocupada;
  final VoidCallback? onTap;

  /// Si la habitación tiene cuentas pendientes de Hostelería (deudas no pagadas).
  final bool tieneCuentasPendientes;

  @override
  Widget build(BuildContext context) {
    final info = [habitacion.piso, habitacion.tipo]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .join(' - ');

    final card = EstadoCard(
      numero: habitacion.numero,
      estado: ocupada ? 'Ocupada' : 'Disponible',
      info: info.isEmpty ? 'HAB ${habitacion.numero}' : info.toUpperCase(),
      color: ocupada ? _ocupadaColor : _disponibleColor,
      onTap: onTap,
    );

    if (!tieneCuentasPendientes) return card;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        card,
        Positioned(
          top: -6,
          right: -6,
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: _cuentasPendientesColor,
              shape: BoxShape.circle,
              border: Border.all(
                color: Theme.of(context).colorScheme.surface,
                width: 2,
              ),
            ),
            child: const Center(
              child: Icon(
                Icons.error_outline,
                size: 8,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }
}