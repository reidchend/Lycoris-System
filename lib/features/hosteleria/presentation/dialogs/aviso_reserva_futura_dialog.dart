import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../widgets/dialog_cerrar_x.dart';

String _fmtFecha(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/'
    '${d.month.toString().padLeft(2, '0')}/${d.year}';

bool _esMismoDia(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Aviso previo al check-in cuando la habitación ya tiene reservas activas
/// para mañana o fechas posteriores.
///
/// Obliga a confirmar con «OK» que el recepcionista leyó el aviso antes de
/// continuar, para que pueda notificar al huésped o cambiar la reserva.
Future<void> showAvisoReservaFuturaDialog(
  BuildContext context, {
  required String habitacionNumero,
  required List<HostelReserva> reservas,
  DateTime? referencia,
}) {
  final hoy = referencia ?? DateTime.now();
  final manana = DateTime(hoy.year, hoy.month, hoy.day + 1);
  final reservadaManana =
      reservas.any((r) => _esMismoDia(r.fechaIngreso, manana));
  final titulo = reservadaManana
      ? 'Habitación $habitacionNumero reservada para mañana'
      : 'Habitación $habitacionNumero con reservas futuras';
  final mensaje = reservadaManana
      ? 'La habitación $habitacionNumero está reservada para mañana. '
          'Debe notificar al huésped o cambiar la reserva de habitación.'
      : 'La habitación $habitacionNumero tiene reservas próximas. '
          'Debe notificar al huésped o cambiar la reserva de habitación.';

  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return DialogoConCerrarX(
        onCerrar: () => Navigator.pop(context),
        child: AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded, color: Colors.orange),
          title: Text(titulo),
          content: SizedBox(
            width: 440,
            height: 300,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(mensaje),
                  if (reservas.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    for (final r in reservas)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• ${_fmtFecha(r.fechaIngreso)} · '
                          '${r.huespedNombre ?? 'Huésped'}',
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    },
  );
}
