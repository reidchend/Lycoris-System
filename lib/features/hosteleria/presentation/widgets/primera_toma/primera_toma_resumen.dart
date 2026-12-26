import 'package:flutter/material.dart';

import '../../../../../core/models/habitacion_models.dart';
import '../../../../../core/models/hosteleria_models.dart';
import '../../../../../core/theme/app_theme.dart';

class PrimeraTomaResumen extends StatelessWidget {
  const PrimeraTomaResumen({
    super.key,
    required this.items,
    required this.filtro,
    required this.busqueda,
    required this.onFiltro,
    required this.onBusqueda,
  });

  final List<AperturaInicialItem> items;
  final String filtro;
  final String busqueda;
  final ValueChanged<String> onFiltro;
  final ValueChanged<String> onBusqueda;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final conteos = <String, int>{
      EstadoHabitacion.libre: 0,
      EstadoHabitacion.aseo: 0,
      EstadoHabitacion.mantenimiento: 0,
      'ocupada': 0,
    };
    for (final item in items) {
      conteos[item.estadoOperativo] = (conteos[item.estadoOperativo] ?? 0) + 1;
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.fact_check_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Carga inicial de habitaciones',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Define el estado operativo, la referencia del huésped y el '
              'saldo inicial de cada habitación. Los cambios se aplican al '
              'guardar la primera toma.',
              style: TextStyle(
                fontSize: 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ChipEstado(
                  etiqueta: 'Todas (${items.length})',
                  icono: Icons.grid_view_outlined,
                  color: scheme.primary,
                  seleccionado: filtro == 'todas',
                  onTap: () => onFiltro('todas'),
                ),
                for (final entry in conteos.entries)
                  _ChipEstado(
                    etiqueta:
                        '${EstadoHabitacion.label(entry.key)} (${entry.value})',
                    icono: switch (entry.key) {
                      'ocupada' => Icons.bed,
                      EstadoHabitacion.aseo => Icons.cleaning_services_outlined,
                      EstadoHabitacion.mantenimiento => Icons.build_outlined,
                      _ => Icons.hotel_outlined,
                    },
                    color: switch (entry.key) {
                      'ocupada' => appColor(context, 'success'),
                      EstadoHabitacion.aseo => appColor(context, 'aseo'),
                      EstadoHabitacion.mantenimiento =>
                        appColor(context, 'warning'),
                      _ => scheme.primary,
                    },
                    seleccionado: filtro == entry.key,
                    onTap: () => onFiltro(entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              onChanged: onBusqueda,
              decoration: const InputDecoration(
                labelText: 'Buscar habitación',
                hintText: 'Número o tipo',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChipEstado extends StatelessWidget {
  const _ChipEstado({
    required this.etiqueta,
    required this.icono,
    required this.color,
    required this.seleccionado,
    required this.onTap,
  });

  final String etiqueta;
  final IconData icono;
  final Color color;
  final bool seleccionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 16, color: color),
          const SizedBox(width: 6),
          Text(etiqueta),
        ],
      ),
      selected: seleccionado,
      showCheckmark: false,
      onSelected: (_) => onTap(),
    );
  }
}
