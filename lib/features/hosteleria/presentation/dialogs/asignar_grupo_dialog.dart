import 'package:flutter/material.dart';

import '../../data/hosteleria_repository.dart';
import '../widgets/dialog_cerrar_x.dart';
import 'grupo_form_dialog.dart';

/// Asigna (o quita) el grupo de una estancia activa.
///
/// Retorna `true` si se guardó un cambio.
Future<bool> showAsignarGrupoDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required int reservaId,
  int? grupoIdActual,
  String? grupoNombreActual,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _AsignarGrupoDialog(
      repo: repo,
      reservaId: reservaId,
      grupoIdActual: grupoIdActual,
      grupoNombreActual: grupoNombreActual,
    ),
  );
  return ok ?? false;
}

class _AsignarGrupoDialog extends StatefulWidget {
  const _AsignarGrupoDialog({
    required this.repo,
    required this.reservaId,
    this.grupoIdActual,
    this.grupoNombreActual,
  });

  final HosteleriaRepository repo;
  final int reservaId;
  final int? grupoIdActual;
  final String? grupoNombreActual;

  @override
  State<_AsignarGrupoDialog> createState() => _AsignarGrupoDialogState();
}

class _AsignarGrupoDialogState extends State<_AsignarGrupoDialog> {
  List<_GrupoOpcion> _grupos = const [];
  int? _seleccion;
  bool _cargando = true;
  bool _guardando = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _seleccion = widget.grupoIdActual;
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final grupos = await widget.repo.getGrupos();
      if (!mounted) return;
      setState(() {
        _grupos = grupos
            .map((g) => _GrupoOpcion(id: g.id, nombre: g.nombre))
            .toList();
        // Si el grupo actual ya no existe/está archivado, conservarlo como opción
        // para no perder el contexto visual.
        final actual = widget.grupoIdActual;
        if (actual != null && _grupos.every((g) => g.id != actual)) {
          final nombre = (widget.grupoNombreActual ?? '').trim();
          _grupos = [
            _GrupoOpcion(
              id: actual,
              nombre: nombre.isEmpty ? 'Grupo actual' : nombre,
            ),
            ..._grupos,
          ];
        }
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar los grupos: $e';
      });
    }
  }

  Future<void> _crearGrupo() async {
    final grupo = await showGrupoFormDialog(context, repo: widget.repo);
    if (grupo == null || !mounted) return;
    setState(() {
      _grupos = [
        ..._grupos,
        _GrupoOpcion(id: grupo.id, nombre: grupo.nombre),
      ]..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
      _seleccion = grupo.id;
      _error = '';
    });
  }

  Future<void> _guardar() async {
    if (_seleccion == widget.grupoIdActual) {
      Navigator.pop(context, false);
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      await widget.repo.asignarReservaAGrupo(
        reservaId: widget.reservaId,
        grupoId: _seleccion,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo asignar el grupo: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DialogoConCerrarX(
      onCerrar: () => Navigator.pop(context, false),
      child: AlertDialog(
        title: const Text('Asignar a grupo'),
      content: SizedBox(
        width: 420,
        child: _cargando
            ? const SizedBox(
                height: 90,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Seleccione el grupo al que pertenece esta habitación. '
                    'Puede dejarla sin grupo.',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    value: _seleccion,
                    decoration: const InputDecoration(
                      labelText: 'Grupo',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Sin grupo'),
                      ),
                      for (final g in _grupos)
                        DropdownMenuItem<int?>(
                          value: g.id,
                          child: Text(g.nombre),
                        ),
                    ],
                    onChanged: _guardando
                        ? null
                        : (v) => setState(() => _seleccion = v),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _guardando ? null : _crearGrupo,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Crear grupo nuevo'),
                    ),
                  ),
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SelectableText(
                      _error,
                      style: TextStyle(color: scheme.error, fontSize: 12.5),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _cargando || _guardando ? null : _guardar,
          child: Text(_guardando ? 'Guardando...' : 'Guardar'),
        ),
      ],
      ),
    );
  }
}

class _GrupoOpcion {
  const _GrupoOpcion({required this.id, required this.nombre});
  final int id;
  final String nombre;
}
