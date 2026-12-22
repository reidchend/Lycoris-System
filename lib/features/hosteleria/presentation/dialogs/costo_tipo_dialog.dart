import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/pos_models.dart';
import '../../data/hosteleria_providers.dart';
import '../../data/hosteleria_repository.dart';

import '../widgets/dialog_cerrar_x.dart';

/// Edita los costos que se cargarán al hacer check-in en un tipo de habitación.
/// - Costo noche: para modalidad noche (se multiplica por noches)
/// - Costo OP: para modalidad horas/OP (se cobra por bloque de horas)
Future<bool> showCostoTipoDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required TipoHabitacion tipo,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => CostoTipoDialog(repo: repo, tipo: tipo),
  );
  return ok ?? false;
}

class CostoTipoDialog extends ConsumerStatefulWidget {
  const CostoTipoDialog({
    super.key,
    required this.repo,
    required this.tipo,
  });

  final HosteleriaRepository repo;
  final TipoHabitacion tipo;

  @override
  ConsumerState<CostoTipoDialog> createState() => _CostoTipoDialogState();
}

class _CostoTipoDialogState extends ConsumerState<CostoTipoDialog> {
  late final TextEditingController _ctrlNoche;
  late final TextEditingController _ctrlHoras;
  late final TextEditingController _ctrlAnticipada;
  bool _guardando = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _ctrlNoche = TextEditingController(text: widget.tipo.costo.toStringAsFixed(2));
    _ctrlHoras = TextEditingController(text: widget.tipo.costoHoras.toStringAsFixed(2));
    _ctrlAnticipada = TextEditingController(
      text: widget.tipo.costoAnticipada.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _ctrlNoche.dispose();
    _ctrlHoras.dispose();
    _ctrlAnticipada.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final costoNoche = double.tryParse(_ctrlNoche.text.trim().replaceFirst(',', '.'));
    final costoHoras = double.tryParse(_ctrlHoras.text.trim().replaceFirst(',', '.'));
    final costoAnticipada =
        double.tryParse(_ctrlAnticipada.text.trim().replaceFirst(',', '.'));

    if (costoNoche == null || costoNoche < 0) {
      setState(() => _error = 'Ingrese un costo nocturno válido (0 o mayor).');
      return;
    }
    if (costoHoras == null || costoHoras < 0) {
      setState(() => _error = 'Ingrese un costo OP válido (0 o mayor).');
      return;
    }
    if (costoAnticipada == null || costoAnticipada < 0) {
      setState(
          () => _error = 'Ingrese un cargo de entrada anticipada válido (0 o mayor).');
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      await widget.repo.actualizarCostosTipo(
        widget.tipo.id,
        costoNoche,
        costoHoras,
        costoAnticipada: costoAnticipada,
      );
      ref.invalidate(hostelTiposHabitacionProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'Error al guardar: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DialogoConCerrarX(
      onCerrar: () => Navigator.pop(context, false),
      child: AlertDialog(
        title: Text('Costos · ${widget.tipo.nombre}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Estos costos se cargan como deuda al hacer check-in según la modalidad.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrlNoche,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Costo por noche',
              border: OutlineInputBorder(),
              helperText: 'Se multiplica por noches en modalidad noche',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrlHoras,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Costo por bloque OP (horas)',
              border: OutlineInputBorder(),
              helperText: 'Se cobra por bloque (ej. 3h) en modalidad horas/OP',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrlAnticipada,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Entrada anticipada (06:00 - 12:00)',
              border: OutlineInputBorder(),
              helperText: 'Cargo único por llegar antes de las 12:00',
            ),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 8),
            SelectableText(_error, style: TextStyle(color: scheme.error)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando ? null : _guardar,
          child: Text(_guardando ? 'Guardando…' : 'Guardar'),
        ),
      ],
      ),
    );
  }
}
