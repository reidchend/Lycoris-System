import 'package:flutter/material.dart';

import '../../../../core/models/pos_models.dart';

/// Casilla destino elegida (mesa o habitación) con su etiqueta legible.
typedef DestinoCasilla = ({int? mesaId, int? habitacionId, String etiqueta});

/// Diálogo para elegir la casilla destino de una comanda (mover o separar).
/// [mesas] deben venir ya filtradas a las libres.
/// [habitacionesLibres] y [habitacionesOcupadas] se muestran por separado:
/// las libres para mover la casilla, las ocupadas para dejar como cuenta
/// pendiente (la habitación ya tiene reserva en Hostelería).
Future<DestinoCasilla?> showMoverComandaDialog(
  BuildContext context, {
  required List<PosMesa> mesas,
  required List<Habitacion> habitacionesLibres,
  required List<Habitacion> habitacionesOcupadas,
  String titulo = 'Mover comanda',
  String? subtitulo,
  bool permitirOcupadas = false,
}) {
  return showDialog<DestinoCasilla>(
    context: context,
    builder: (ctx) => _MoverComandaDialog(
      mesas: mesas,
      habitacionesLibres: habitacionesLibres,
      habitacionesOcupadas: habitacionesOcupadas,
      titulo: titulo,
      subtitulo: subtitulo,
      permitirOcupadas: permitirOcupadas,
    ),
  );
}

String etiquetaMesa(PosMesa m) {
  final extra = [m.nombre, m.zona]
      .whereType<String>()
      .where((s) => s.isNotEmpty)
      .join(' · ');
  return 'Mesa ${m.numero}${extra.isNotEmpty ? ' · $extra' : ''}';
}

String etiquetaHabitacion(Habitacion h) {
  final extra = [h.tipo, h.piso == null ? null : 'Piso ${h.piso}']
      .whereType<String>()
      .where((s) => s.isNotEmpty)
      .join(' · ');
  return 'Hab ${h.numero}${extra.isNotEmpty ? ' · $extra' : ''}';
}

class _MoverComandaDialog extends StatelessWidget {
  const _MoverComandaDialog({
    required this.mesas,
    required this.habitacionesLibres,
    required this.habitacionesOcupadas,
    required this.titulo,
    this.subtitulo,
    this.permitirOcupadas = false,
  });

  final List<PosMesa> mesas;
  final List<Habitacion> habitacionesLibres;
  final List<Habitacion> habitacionesOcupadas;
  final String titulo;
  final String? subtitulo;
  final bool permitirOcupadas;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final todasVacias = mesas.isEmpty &&
        habitacionesLibres.isEmpty &&
        (habitacionesOcupadas.isEmpty || !permitirOcupadas);
    return AlertDialog(
      title: Text(titulo),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (subtitulo != null) ...[
                Text(subtitulo!,
                    style: TextStyle(
                        fontSize: 12, color: scheme.onSurfaceVariant)),
                const SizedBox(height: 12),
              ],
              if (todasVacias)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No hay casillas disponibles.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              if (mesas.isNotEmpty) ...[
                _seccion(context, Icons.restaurant, 'Mesas',
                    const Color(0xFFEF5350)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in mesas)
                      _chip(
                        context,
                        etiquetaMesa(m),
                        const Color(0xFFEF5350),
                        () => Navigator.pop(context, (
                          mesaId: m.id,
                          habitacionId: null,
                          etiqueta: etiquetaMesa(m),
                        )),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              if (habitacionesLibres.isNotEmpty) ...[
                _seccion(context, Icons.hotel, 'Habitaciones libres',
                    const Color(0xFF4FC3F7)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final h in habitacionesLibres)
                      _chip(
                        context,
                        etiquetaHabitacion(h),
                        const Color(0xFF4FC3F7),
                        () => Navigator.pop(context, (
                          mesaId: null,
                          habitacionId: h.id,
                          etiqueta: etiquetaHabitacion(h),
                        )),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              if (permitirOcupadas && habitacionesOcupadas.isNotEmpty) ...[
                _seccion(
                    context,
                    Icons.bed,
                    'Habitaciones ocupadas (cuenta pendiente)',
                    const Color(0xFFFFA726)),
                const SizedBox(height: 8),
                const Text(
                    'Seleccionar una habitación ocupada dejará la comanda como '
                    'cuenta pendiente del huésped de esa habitación.',
                    style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFFFFA726),
                        fontStyle: FontStyle.italic)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final h in habitacionesOcupadas)
                      _chip(
                        context,
                        etiquetaHabitacion(h),
                        const Color(0xFFFFA726),
                        () => Navigator.pop(context, (
                          mesaId: null,
                          habitacionId: h.id,
                          etiqueta: '${etiquetaHabitacion(h)} (ocupada)',
                        )),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
      ],
    );
  }

  Widget _seccion(
      BuildContext context, IconData icono, String texto, Color color) {
    return Row(
      children: [
        Icon(icono, size: 16, color: color),
        const SizedBox(width: 6),
        Text(texto,
            style: TextStyle(fontWeight: FontWeight.bold, color: color)),
      ],
    );
  }

  Widget _chip(
      BuildContext context, String label, Color color, VoidCallback onTap) {
    return ActionChip(
      onPressed: onTap,
      avatar: Icon(Icons.meeting_room_outlined, size: 16, color: color),
      label: Text(label),
    );
  }
}
