import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../activos/data/activo.dart';
import '../../../activos/data/activos_providers.dart';

/// Diálogo de solo lectura que lista los activos del inventario cuya
/// ubicación corresponde a la habitación seleccionada en el grid de Hostelería.
///
/// La comparación es tolerante a cómo se haya registrado la ubicación en el
/// inventario: `'5'`, `'05'`, `'hab05'`, `'hab005'`, `'HAB05'`, `'Hab 5'`,
/// `'habitación 5'` apuntan todas a la habitación 5, sin confundirlas con
/// ubicaciones generales como `'Piso 5'` o `'Almacén 5'`.
class HabitacionActivosDialog extends ConsumerStatefulWidget {
  const HabitacionActivosDialog({
    super.key,
    required this.numeroHabitacion,
    this.ubicacion,
  });

  final String numeroHabitacion;

  /// Ubicación exacta alternativa si [numeroHabitacion] no es un número.
  final String? ubicacion;

  @override
  ConsumerState<HabitacionActivosDialog> createState() =>
      _HabitacionActivosDialogState();
}

class _HabitacionActivosDialogState
    extends ConsumerState<HabitacionActivosDialog> {
  Future<List<Map<String, dynamic>>>? _fut;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repo = ref.read(activosRepoProvider);
    _fut = repo?.getActivosConFiltros(
      habitacion: widget.numeroHabitacion,
      ubicacion: widget.ubicacion ?? widget.numeroHabitacion,
    );
  }

  @override
  void didUpdateWidget(covariant HabitacionActivosDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.numeroHabitacion != widget.numeroHabitacion ||
        oldWidget.ubicacion != widget.ubicacion) {
      final repo = ref.read(activosRepoProvider);
      _fut = repo?.getActivosConFiltros(
        habitacion: widget.numeroHabitacion,
        ubicacion: widget.ubicacion ?? widget.numeroHabitacion,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final numeroHabitacion = widget.numeroHabitacion;

    if (_fut == null) {
      return AlertDialog(
        title: Text('Activos de la habitación $numeroHabitacion'),
        content: const Text('Base de datos no disponible.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      );
    }

    final fut = _fut!;

    return AlertDialog(
      title: Text('Activos de la habitación $numeroHabitacion'),
      content: SizedBox(
        width: 620,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: fut,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 180,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snap.hasError) {
              return SizedBox(
                height: 120,
                child: Center(
                  child: Text(
                    'Error cargando activos: ${snap.error}',
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              );
            }
            final filas = snap.data ?? const <Map<String, dynamic>>[];
            if (filas.isEmpty) {
              return SizedBox(
                height: 100,
                child: Center(
                  child: Text(
                    'Sin activos asignados a esta habitación.',
                    style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontStyle: FontStyle.italic),
                  ),
                ),
              );
            }
            return ListView.builder(
              shrinkWrap: true,
              itemCount: filas.length,
              itemBuilder: (_, i) {
                final f = filas[i];
                final activo = Activo.fromMap(f);
                final valor = activo.valor > 0
                    ? 'Bs ${activo.valor.toStringAsFixed(2)}'
                    : 'Sin valor';
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    leading: const Icon(Icons.inventory_2_outlined, size: 24),
                    title: Text(
                      activo.nombre,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if ((activo.codigo ?? '').trim().isNotEmpty)
                          Text(
                            'Placa: ${activo.codigo}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        Text(
                          '${activo.categoria} · ${activo.estado}',
                          style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant),
                        ),
                        Text(valor,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                  ),
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
