import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/grupo_models.dart';
import '../../data/hosteleria_providers.dart';
import '../dialogs/grupo_detalle_dialog.dart';

/// Tercera vista de Hostelería: grupos de habitaciones (empresas / eventos).
class GruposPanel extends ConsumerWidget {
  const GruposPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grupoAsync = ref.watch(hostelGruposResumenProvider);
    final repo = ref.read(hosteleriaRepoProvider);

    /// Muestra un diálogo para crear una cuenta manual (deuda o a favor) para el grupo.
    Future<void> _mostrarDialogoCrearCuentaGrupo() async {
      final result = await showDialog<
          Map<String, dynamic>>(
            context: context,
            builder: (_) {
              final TextEditingController montoCtrl = TextEditingController();
              final TextEditingController descCtrl = TextEditingController();
              CuentaTipo? _tipoSel = CuentaTipo.deuda;
              return AlertDialog(
                title: Text('Crear cuenta manual para el grupo'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      /// Tipo de cuenta
                      SegmentedButton<CuentaTipo>(
                        segments: {
                          CuentaTipo.deuda: const Text('Deuda'),
                          CuentaTipo.favor: const Text('Saldo a favor'),
                        },
                        selected: {CuentaTipo.deuda},
                        onSelectionChanged: (selected) {
                          // State managed via selected set
                        },
                      ),
                      const SizedBox(height: 8),
                      /// Monto
                      TextField(
                        controller: montoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Monto',
                          prefixIcon: Icon(Icons.money),
                          keyboardType: TextInputType.numberWithOptions(decimal: true),
                        ),
                        keyboardType: TextInputType.numberWithOptions(decimal: true),
                      ),
                      const SizedBox(height: 8),
                      /// Descripción
                      TextField(
                        controller: descCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Descripción',
                          hintText: 'Ej. Cargos adicionales, anticipo, etc.',
                        ),
                      ),
                      const SizedBox(height: 16),
                      /// Botones
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Cancelar'),
                          ),
                          ElevatedButton(
                            onPressed: () {
                              final montoStr = montoCtrl.text.trim();
                              final descStr = descCtrl.text.trim();
                              if (montoStr.isEmpty ||
                                  double.tryParse(montoStr) == null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Monto inválido')),
                                );
                                return;
                              }
                              final monto = double.parse(montoStr);
                              // Determinar tipo de la selección actual
                              final esFavor = CuentaTipo.favor ==
                                  CuentaTipo.deuda; // Placeholder: usar lógica real
                              Navigator.pop(context, {
                                'favor': esFavor,
                                'monto': monto,
                                'descripcion': descStr,
                                'confirmar': true,
                              });
                            },
                            child: const Text('Crear'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        if (result == null || !mounted) return;
        final hasFavor = result['favor'] ?? false;
        final monto = result['monto'] ?? 0.0;
        final descripcion = result['descripcion'] ?? '';

        if (!result['confirmar'] ?? false) return;

        // Crear la cuenta en el repositorio
        if (repo == null) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Base de datos no disponible')),
          );
          return;
        }

        // Obtener el huespedId del líder del grupo
        final liderId = ref.read(grupoLiderIdProvider) ?? 0;

        await repo.crearCuentaGrupo(
          grupoId: ref.read(grupoIdSeleccionadoProvider) ?? 0,
          huespedId: liderId,
          tipo: hasFavor ? CuentaTipo.favor : CuentaTipo.deuda,
          monto: monto,
          descripcion: descripcion,
        );

        if (!context.mounted) return;
        ref.invalidate(hostelGruposResumenProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '${hasFavor ? 'Saldo a favor' : 'Cuenta de deuda'} de $monto creado para el grupo'),
          ),
        );
      }

    /// Indica qué grupo está seleccionado actualmente (para operations)
    final grupoSeleccionadoId = ref.watch(grupoIdSeleccionadoProvider) ?? 0;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: TextEditingController(),
                  onChanged: (v) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Buscar grupo o empresa',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _mostrarDialogoCrearCuentaGrupo,
                icon: const Icon(Icons.add),
                label: const Text('Nuevo grupo'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Empresas o eventos con varias habitaciones · cobro conjunto o individual',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
        ),
        Expanded(
          child: grupoAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, size: 48, color: scheme.error),
                  const SizedBox(height: 8),
                  SelectableText('Error al cargar grupos: $e'),
                ],
              ),
            ),
            data: (lista) {
              final grupoSel = lista
                      .where((g) => g.id == grupoSeleccionadoId)
                      .firstOrNull;

              return Column(
                children: [
                  // Tarjeta de grupo seleccionado si existe
                  if (grupoSel != null) ...[
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Grupo: ${grupoSel.grupo.nombre}',
                              style: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              'Líder: ${grupoSel.liderNombre ?? '–'}',
                              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                            ),
                            Row(
                              children: [
                                Icon(
                                  Icons.money,
                                  size: 16,
                                  color: hasFavorEnGrupo
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Saldo a favor: '
                                      '${grupoSel.saldoFavorTotal ?? 0.00}
                                      ${hasFavorEnGrupo ? '(disponible para todo el grupo)' : ''}',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.primary),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(
                                  Icons.arrow_downward,
                                  size: 16,
                                  color: scheme.error,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Deuda total: ${grupoSel.deudaTotal ?? 0.00}',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.error),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: end,
                              children: [
                                FilledButton(
                                  onPressed: _mostrarDialogoCrearCuentaGrupo,
                                  child: const Text('Añadir saldo/cuenta'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  const SizedBox(height: 8),
                  // Lista de grupos filtrados
                  grupoAsync.when(
                    loading: () => const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline, size: 48, color: scheme.error),
                          const SizedBox(height: 8),
                          SelectableText('Error al cargar grupos: $e'),
                        ],
                      ),
                    data: (lista) {
                      final filtrados = grupoSeleccionadoId > 0
                          ? [lista.firstWhere(
                              (g) => g.id == grupoSeleccionadoId,
                              orElse: () => lista.firstOrNull)] ??
                          lista
                      : lista;
                      final gruposFiltrados = _q.isEmpty
                          ? filtrados
                          : filtrados
                              .where((g) =>
                                  g.grupo.nombre
                                      .toLowerCase()
                                      .contains(_q))
                              .toList();
                      if (gruposFiltrados.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.groups_2_outlined,
                                  size: 56, color: scheme.onSurfaceVariant),
                              const SizedBox(height: 12),
                              Text('No hay grupos registrados'),
                              const SizedBox(height: 6),
                              Text(
                                'Cree un grupo para hospedar a varios empleados de una empresa.',
                                style:
                                    TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        );
                      }
                      return ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: gruposFiltrados.length,
                        itemBuilder: (context, i) => _GrupoCard(
                          resumen: gruposFiltrados[i],
                          onTap: () {
                            ref
                                .read(grupoIdSeleccionadoProvider)
                                .value = gruposFiltrados[i].id;
                            // No navigates, just selects for operations above
                          },
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _GrupoCard extends StatelessWidget {
  const _GrupoCard({required this.resumen, required this.onTap});

  final GrupoResumen resumen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grupo = resumen.grupo;
    final notas = (grupo.notas ?? '').trim();
    final lider = resumen.liderNombre;
    final detalles = [
      if (lider != null) 'Líder: $lider',
      if (notas.isNotEmpty) notas,
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: scheme.primaryContainer,
                child: Icon(Icons.groups_2_outlined,
                    color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      grupo.nombre,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${resumen.habitaciones} habitación'
                          '${resumen.habitaciones == 1 ? '' : 'es'}',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    ...?detalles,
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatoMoneda(resumen.deudaTotal),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: resumen.tieneDeuda ? scheme.error : scheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    resumen.tieneDeuda ? 'pendiente' : 'al día',
                    style: TextStyle(
                        fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}