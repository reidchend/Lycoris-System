import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/habitacion_models.dart';
import '../../../../core/models/hosteleria_models.dart';
import '../../data/hosteleria_repository.dart';

/// Diálogo de check-in grupal: registra el ingreso de varias habitaciones a la
/// vez, asignando un titular por habitación y marcando todas como ocupadas.
class CheckinGrupalDialog extends ConsumerStatefulWidget {
  const CheckinGrupalDialog({
    super.key,
    required this.repo,
    required this.habitaciones,
    required this.reservasPorHabitacion,
  });

  final HosteleriaRepository repo;
  final List<Habitacion> habitaciones;
  final Map<int, HostelReserva> reservasPorHabitacion;

  @override
  ConsumerState<CheckinGrupalDialog> createState() => _CheckinGrupalDialogState();
}

class _CheckinGrupalDialogState extends ConsumerState<CheckinGrupalDialog> {
  /// Huésped asignado por habitación (map: habitacionId -> nombre).
  final Map<int, String> _huespedPorHabitacion = {};

  /// Documento compartido para todo el grupo (opcional).
  final _documentoGrupoCtrl = TextEditingController();

  /// Carga en curso.
  bool _cargando = false;

  /// Error de validación.
  String? _error;

  @override
  void initState() {
    super.initState();
    // Inicializar huéspedes con los existentes de cada reserva.
    for (final h in widget.habitaciones) {
      final r = widget.reservasPorHabitacion[h.id];
      _huespedPorHabitacion[h.id] = r?.huespedNombre ?? '';
    }
  }

  @override
  void dispose() {
    _documentoGrupoCtrl.dispose();
    super.dispose();
  }

  /// Ejecuta el check-in de todas las habitaciones seleccionadas.
  Future<void> _procesarCheckinGrupal() async {
    setState(() {
      _cargando = true;
      _error = null;
    });

    try {
      for (final h in widget.habitaciones) {
        final r = widget.reservasPorHabitacion[h.id];
        if (r == null) continue;

        final titular = HostelHuesped(
          id: r.huespedId,
          nombre:
              _huespedPorHabitacion[h.id]?.trim().isNotEmpty == true
                  ? _huespedPorHabitacion[h.id]!.trim()
                  : (r.huespedNombre?.trim().isNotEmpty == true
                      ? r.huespedNombre!.trim()
                      : 'Huésped H${h.numero}'),
          numeroDocumento: _documentoGrupoCtrl.text.trim().isNotEmpty
              ? _documentoGrupoCtrl.text.trim()
              : null,
        );

        await widget.repo.realizarCheckInCompleto(
          reservaId: r.id,
          titular: titular,
          grupoId: null,
          capacidadMax: h.maxPersonas,
          modalidad: ModalidadEstancia.noche,
          noches: 1,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'Error al procesar el check-in grupal: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: const Text('Check-in grupal'),
      content: SizedBox(
        width: 600,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Documento del grupo (opcional)',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _documentoGrupoCtrl,
              decoration: const InputDecoration(
                labelText: 'Cédula, RIF o pasaporte',
                hintText: 'Aplicado a todas las habitaciones',
              ),
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 8),
            const Text(
              'Habitaciones y huéspedes',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: (70 * widget.habitaciones.length + 40).clamp(0, 300).toDouble(),
              child: ListView.builder(
                itemCount: widget.habitaciones.length,
                itemBuilder: (context, i) {
                  final h = widget.habitaciones[i];
                  final r = widget.reservasPorHabitacion[h.id];
                  final huespedActual =
                      _huespedPorHabitacion[h.id] ??
                          (r?.huespedNombre ?? '')
                          .trim();
                  return ListTile(
                    leading: CircleAvatar(
                      child: Text(h.numero.toString()),
                    ),
                    title: Text('Habitación ${h.numero}'),
                    subtitle: Text(
                      huespedActual.isNotEmpty
                          ? huespedActual
                          : 'Sin asignar',
                    ),
                    trailing: SizedBox(
                      width: 140,
                      child: TextField(
                        onChanged: (v) =>
                            _huespedPorHabitacion[h.id] = v.trim(),
                        decoration: InputDecoration(
                          labelText: 'Huésped',
                          labelStyle: const TextStyle(fontSize: 11),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          isDense: true,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${widget.habitaciones.length} habitación'
                  '${widget.habitaciones.length == 1 ? '' : 's'} se registrará'
                  '${widget.habitaciones.length == 1 ? '' : 'án'} como ocupada.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: scheme.error, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _cargando ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _cargando ? null : _procesarCheckinGrupal,
          child: _cargando
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Registrar check-in'),
        ),
      ],
    );
  }
}
