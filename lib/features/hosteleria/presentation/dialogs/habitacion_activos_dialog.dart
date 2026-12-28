import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../activos/data/activo.dart';
import '../../../activos/data/activos_providers.dart';

/// Diálogo de solo lectura que lista los activos del inventario cuya
/// ubicación coincide con el número de la habitación seleccionada en el
/// grid de Hostelería.
///
/// Vincula ambas tablas por el campo `ubicacion` de `activos`, que debe
/// coincidir con `Habitacion.numero` (mismo identificador de habitación en
/// Hostelería y en Inventario de Activos).
class HabitacionActivosDialog extends ConsumerWidget {
  const HabitacionActivosDialog({
    super.key,
    required this.numeroHabitacion,
    this.ubicacion,
  });

  final String numeroHabitacion;
  final String? ubicacion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(activosRepoProvider);
    final scheme = Theme.of(context).colorScheme;

    if (repo == null) {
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

    final filtroUbicacion = ubicacion ?? numeroHabitacion;
    final fut = repo.getActivosConFiltros(ubicacion: filtroUbicacion);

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
