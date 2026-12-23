import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_reporte_providers.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_reporte_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/reporte_ingresos_charts.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/reporte_kpi_card.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/reporte_ocupacion_chart.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/reporte_seccion_titulo.dart';

/// Pantalla de reportes de Hostelería: KPIs, ocupación, ingresos y top huéspedes.
class HosteleriaReportesScreen extends ConsumerStatefulWidget {
  const HosteleriaReportesScreen({super.key});

  @override
  ConsumerState<HosteleriaReportesScreen> createState() =>
      _HosteleriaReportesScreenState();
}

class _HosteleriaReportesScreenState
    extends ConsumerState<HosteleriaReportesScreen> {
  Timer? _timerAutoRefresh;

  @override
  void initState() {
    super.initState();
    _timerAutoRefresh = Timer.periodic(const Duration(minutes: 5), (_) {
      if (mounted) _refrescar();
    });
  }

  @override
  void dispose() {
    _timerAutoRefresh?.cancel();
    super.dispose();
  }

  void _refrescar() {
    ref.invalidate(hostelKpisProvider);
    ref.invalidate(hostelOcupacionDiaProvider);
    ref.invalidate(hostelOcupacionSemanaProvider);
    ref.invalidate(hostelOcupacionMesProvider);
    ref.invalidate(hostelIngresosPorTipoProvider);
    ref.invalidate(hostelIngresosPorModalidadProvider);
    ref.invalidate(hostelIngresosPorDiaProvider);
    ref.invalidate(hostelTopHuespedesProvider);
    ref.invalidate(hostelIngresosPorGrupoProvider);
  }

  Future<void> _cambiarRango(ReporteRango rango) async {
    ref.read(hostelReporteRangoProvider.notifier).state = rango;
  }

  Future<void> _selectorFechaPersonalizado() async {
    final rangoActual = ref.read(hostelReporteRangoProvider);
    final ahora = DateTime.now();
    final resultado = await showDateRangePicker(
      context: context,
      firstDate: DateTime(ahora.year - 2),
      lastDate: ahora.add(const Duration(days: 365)),
      initialDateRange: DateTimeRange(
        start: rangoActual.desde,
        end: rangoActual.hasta,
      ),
      locale: const Locale('es', 'ES'),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme,
        ),
        child: child!,
      ),
    );
    if (resultado != null && mounted) {
      await _cambiarRango(
          ReporteRango(desde: resultado.start, hasta: resultado.end));
    }
  }

  String _labelRango(ReporteRango r) {
    final mismoDia = r.desde.day == r.hasta.day &&
        r.desde.month == r.hasta.month &&
        r.desde.year == r.hasta.year;
    if (mismoDia) {
      return '${r.desde.day.toString().padLeft(2, '0')}/${r.desde.month.toString().padLeft(2, '0')}/${r.desde.year}';
    }
    return '${r.desde.day.toString().padLeft(2, '0')}/${r.desde.month.toString().padLeft(2, '0')}/${r.desde.year} - '
        '${r.hasta.day.toString().padLeft(2, '0')}/${r.hasta.month.toString().padLeft(2, '0')}/${r.hasta.year}';
  }

  @override
  Widget build(BuildContext context) {
    final rango = ref.watch(hostelReporteRangoProvider);
    final kpis = ref.watch(hostelKpisProvider);
    final ocupacionDia = ref.watch(hostelOcupacionDiaProvider);
    final ocupacionSemana = ref.watch(hostelOcupacionSemanaProvider);
    final ocupacionMes = ref.watch(hostelOcupacionMesProvider);
    final ingresosTipo = ref.watch(hostelIngresosPorTipoProvider);
    final ingresosModalidad = ref.watch(hostelIngresosPorModalidadProvider);
    final ingresosDia = ref.watch(hostelIngresosPorDiaProvider);
    final topHuespedes = ref.watch(hostelTopHuespedesProvider);
    final ingresosGrupo = ref.watch(hostelIngresosPorGrupoProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reportes Hostelería'),
        actions: [
          PopupMenuButton<ReporteRango>(
            tooltip: 'Rango predefinido',
            icon: const Icon(Icons.date_range),
            onSelected: _cambiarRango,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: null,
                enabled: false,
                child: Text('Rangos rápidos'),
              ),
              PopupMenuItem(
                value: ReporteRango.semanaActual(),
                child: const Text('Esta semana'),
              ),
              PopupMenuItem(
                value: ReporteRango.mesActual(),
                child: const Text('Este mes'),
              ),
              PopupMenuItem(
                value: ReporteRango.anoActual(),
                child: const Text('Este año'),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                onTap: _selectorFechaPersonalizado,
                child: const ListTile(
                  leading: Icon(Icons.calendar_month),
                  title: Text('Personalizado…'),
                  dense: true,
                ),
              ),
            ],
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: _labelRango(rango),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Text(
                  _labelRango(rango),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _refrescar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _refrescar(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            kpis.when(
              loading: () => const KpiRow(children: [
                KpiSkeleton(),
                KpiSkeleton(),
                KpiSkeleton(),
                KpiSkeleton(),
              ]),
              error: (e, _) => Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText('Error cargando KPIs: $e',
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
              data: (k) => KpiRow(children: [
                KpiCard(
                  titulo: 'Ocupación media',
                  valor: k.ocupacionPromedio,
                  esPorcentaje: true,
                  icono: Icons.hotel,
                  color: k.ocupacionPromedio >= 70
                      ? const Color(0xFF4CAF50)
                      : k.ocupacionPromedio >= 40
                          ? const Color(0xFFFF9800)
                          : Theme.of(context).colorScheme.error,
                  subtitulo: '${k.diasPeriodo} días analizados',
                ),
                KpiCard(
                  titulo: 'Ingresos totales',
                  valor: k.ingresosTotales,
                  esMoneda: true,
                  icono: Icons.attach_money,
                  color: Theme.of(context).colorScheme.primary,
                  subtitulo: '${k.totalEstancias} estancias',
                ),
                KpiCard(
                  titulo: 'ADR (tarifa prom.)',
                  valor: k.adr,
                  esMoneda: true,
                  icono: Icons.trending_up,
                  color: const Color(0xFF00BCD4),
                ),
                KpiCard(
                  titulo: 'RevPAR',
                  valor: k.revpar,
                  esMoneda: true,
                  icono: Icons.analytics,
                  color: const Color(0xFFE91E63),
                  subtitulo:
                      '${k.totalHabitaciones} hab. × ${k.diasPeriodo} días',
                ),
              ]),
            ),
            const SizedBox(height: 24),
            SeccionTituloReporte(
              titulo: 'Ocupación',
              icono: Icons.bed,
              accion: PopupMenuButton<OcupacionVista>(
                icon: const Icon(Icons.view_list),
                tooltip: 'Cambiar vista',
                onSelected: (v) => setState(() => _ocupacionVista = v),
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: OcupacionVista.dia,
                    child: Text('Por día (barras)'),
                  ),
                  const PopupMenuItem(
                    value: OcupacionVista.semana,
                    child: Text('Por semana (promedio)'),
                  ),
                  const PopupMenuItem(
                    value: OcupacionVista.mes,
                    child: Text('Por mes (promedio)'),
                  ),
                  const PopupMenuItem(
                    value: OcupacionVista.lista,
                    child: Text('Lista de días'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            _OcupacionContent(
              vista: _ocupacionVista,
              dia: ocupacionDia,
              semana: ocupacionSemana,
              mes: ocupacionMes,
            ),
            const SizedBox(height: 24),
            const SeccionTituloReporte(
              titulo: 'Ingresos diarios',
              icono: Icons.show_chart,
            ),
            const SizedBox(height: 8),
            ingresosDia.when(
              loading: () => const ChartSkeleton(),
              error: (e, _) => ErrorChart('Error: $e'),
              data: (d) => IngresosPorDiaChart(datos: d),
            ),
            const SizedBox(height: 24),
            const SeccionTituloReporte(
              titulo: 'Ingresos por tipo de habitación',
              icono: Icons.category,
            ),
            const SizedBox(height: 8),
            ingresosTipo.when(
              loading: () => const ChartSkeleton(),
              error: (e, _) => ErrorChart('Error: $e'),
              data: (d) => Column(
                children: [
                  IngresosPorTipoChart(datos: d),
                  const SizedBox(height: 12),
                  IngresosPorTipoTable(datos: d),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const SeccionTituloReporte(
              titulo: 'Ingresos por modalidad',
              icono: Icons.access_time,
            ),
            const SizedBox(height: 8),
            ingresosModalidad.when(
              loading: () => const ChartSkeleton(),
              error: (e, _) => ErrorChart('Error: $e'),
              data: (d) => IngresosModalidadList(datos: d),
            ),
            const SizedBox(height: 24),
            const SeccionTituloReporte(
              titulo: 'Top huéspedes',
              icono: Icons.emoji_events,
            ),
            const SizedBox(height: 8),
            topHuespedes.when(
              loading: () => const ListSkeleton(),
              error: (e, _) => ErrorChart('Error: $e'),
              data: (d) => TopHuespedesTable(datos: d),
            ),
            const SizedBox(height: 24),
            const SeccionTituloReporte(
              titulo: 'Ingresos por grupo / empresa',
              icono: Icons.groups,
            ),
            const SizedBox(height: 8),
            ingresosGrupo.when(
              loading: () => const ListSkeleton(),
              error: (e, _) => ErrorChart('Error: $e'),
              data: (d) => IngresosPorGrupoTable(datos: d),
            ),
            const SizedBox(height: 24),
            const SeccionTituloReporte(
              titulo: 'Exportar',
              icono: Icons.download,
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _exportarExcel(rango),
                        icon: const Icon(Icons.table_chart, size: 18),
                        label: const Text('Exportar a Excel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _exportarPdf(rango),
                        icon: const Icon(Icons.picture_as_pdf, size: 18),
                        label: const Text('Exportar a PDF'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  OcupacionVista _ocupacionVista = OcupacionVista.dia;

  void _exportarExcel(ReporteRango rango) {
    // TODO: implementar con paquete `excel`
  }

  void _exportarPdf(ReporteRango rango) {
    // TODO: implementar con paquete `pdf` o `printing`
  }
}

enum OcupacionVista { dia, semana, mes, lista }

class _OcupacionContent extends StatelessWidget {
  const _OcupacionContent({
    required this.vista,
    required this.dia,
    required this.semana,
    required this.mes,
  });

  final OcupacionVista vista;
  final AsyncValue<List<OcupacionDia>> dia;
  final AsyncValue<List<OcupacionSemana>> semana;
  final AsyncValue<List<OcupacionMes>> mes;

  @override
  Widget build(BuildContext context) {
    switch (vista) {
      case OcupacionVista.dia:
        return dia.when(
          loading: () => const ChartSkeleton(),
          error: (e, _) => ErrorChart('Error: $e'),
          data: (d) => OcupacionBarChart(datos: d),
        );
      case OcupacionVista.semana:
        return semana.when(
          loading: () => const ChartSkeleton(),
          error: (e, _) => ErrorChart('Error: $e'),
          data: (d) => OcupacionSemanaList(datos: d),
        );
      case OcupacionVista.mes:
        return mes.when(
          loading: () => const ChartSkeleton(),
          error: (e, _) => ErrorChart('Error: $e'),
          data: (d) => OcupacionMesList(datos: d),
        );
      case OcupacionVista.lista:
        return dia.when(
          loading: () => const ListSkeleton(),
          error: (e, _) => ErrorChart('Error: $e'),
          data: (d) => OcupacionDiaList(datos: d),
        );
    }
  }
}

class OcupacionSemanaList extends StatelessWidget {
  const OcupacionSemanaList({super.key, required this.datos});

  final List<OcupacionSemana> datos;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.calendar_view_week, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                const Text('Ocupación semanal (promedio)',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const Divider(height: 1),
          for (var i = 0; i < datos.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            _FilaSemana(dato: datos[i]),
          ],
          if (datos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Sin datos',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}

class _FilaSemana extends StatelessWidget {
  const _FilaSemana({required this.dato});

  final OcupacionSemana dato;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pct = dato.promedioOcupacion.clamp(0.0, 100.0);
    final colorBarra = pct >= 80
        ? const Color(0xFF4CAF50)
        : pct >= 50
            ? const Color(0xFFFF9800)
            : scheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(
              'Sem ${dato.semanaInicio.day}/${dato.semanaInicio.month}',
              style: TextStyle(fontSize: 12, color: scheme.onSurface),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${pct.toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colorBarra,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: pct / 100,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  backgroundColor: scheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation(colorBarra),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class OcupacionMesList extends StatelessWidget {
  const OcupacionMesList({super.key, required this.datos});

  final List<OcupacionMes> datos;

  static const _meses = [
    'Ene',
    'Feb',
    'Mar',
    'Abr',
    'May',
    'Jun',
    'Jul',
    'Ago',
    'Sep',
    'Oct',
    'Nov',
    'Dic'
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.calendar_month, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                const Text('Ocupación mensual (promedio)',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const Divider(height: 1),
          for (var i = 0; i < datos.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(
                      '${_meses[datos[i].mes - 1]} ${datos[i].ano}',
                      style: TextStyle(fontSize: 12, color: scheme.onSurface),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '${datos[i].promedioOcupacion.toStringAsFixed(1)}%',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: datos[i].promedioOcupacion >= 80
                                    ? const Color(0xFF4CAF50)
                                    : datos[i].promedioOcupacion >= 50
                                        ? const Color(0xFFFF9800)
                                        : scheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: (datos[i].promedioOcupacion / 100)
                              .clamp(0.0, 1.0),
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(3),
                          backgroundColor: scheme.surfaceContainerHighest,
                          valueColor: AlwaysStoppedAnimation(
                              datos[i].promedioOcupacion >= 80
                                  ? const Color(0xFF4CAF50)
                                  : datos[i].promedioOcupacion >= 50
                                      ? const Color(0xFFFF9800)
                                      : scheme.primary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (datos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Sin datos',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}

class IngresosModalidadList extends StatelessWidget {
  const IngresosModalidadList({super.key, required this.datos});

  final List<IngresoPorModalidad> datos;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.access_time, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                const Text('Ingresos por modalidad',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const Divider(height: 1),
          for (var i = 0; i < datos.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    datos[i].modalidad == ModalidadEstancia.horas
                        ? Icons.timer
                        : Icons.nights_stay,
                    size: 20,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          datos[i].modalidad.label,
                          style:
                              TextStyle(fontSize: 13, color: scheme.onSurface),
                        ),
                        Text(
                          '${datos[i].estancias} estancias',
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    formatoMoneda(datos[i].total),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (datos.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Sin datos',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}
