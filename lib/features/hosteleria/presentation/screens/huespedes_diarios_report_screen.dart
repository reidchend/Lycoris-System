import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_file/open_file.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/hostel_excel_export.dart';
import '../../data/hostel_reporte_providers.dart';

/// Pantalla del reporte diario de huéspedes con exportación a Excel e impresión.
///
/// Diseño mejorado: tarjetas por huésped con badges de estado, resumen de KPIs
/// en el header y agrupación visual de fechas (operativa 12:00 vs entrega real),
/// entrada anticipada y grupo.
class HuespedesDiariosReportScreen extends ConsumerStatefulWidget {
  const HuespedesDiariosReportScreen({super.key});

  @override
  ConsumerState<HuespedesDiariosReportScreen> createState() =>
      _HuespedesDiariosReportScreenState();
}

class _HuespedesDiariosReportScreenState
    extends ConsumerState<HuespedesDiariosReportScreen> {
  bool _exportando = false;

  @override
  Widget build(BuildContext context) {
    final huespedesAsync = ref.watch(hostelHuespedesDiariosProvider);
    final rango = ref.watch(hostelReporteRangoProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Huéspedes Diarios'),
        actions: [
          // Selector de rango
          PopupMenuButton<ReporteRango>(
            tooltip: 'Rango predefinido',
            icon: const Icon(Icons.date_range),
            onSelected: (r) =>
                ref.read(hostelReporteRangoProvider.notifier).state = r,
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
          // Rango actual
          Tooltip(
            message: '${_fmt(rango.desde)} - ${_fmt(rango.hasta)}',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Text(
                  '${_fmt(rango.desde)} - ${_fmt(rango.hasta)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Exportar Excel
          _exportando
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : IconButton(
                  tooltip: 'Exportar a Excel',
                  icon: const Icon(Icons.table_chart),
                  onPressed: huespedesAsync.maybeWhen(
                    data: (data) => data.isNotEmpty ? _exportarExcel : null,
                    orElse: () => null,
                  ),
                ),
          const SizedBox(width: 8),
          // Imprimir / PDF
          IconButton(
            tooltip: 'Imprimir / Guardar PDF',
            icon: const Icon(Icons.picture_as_pdf),
            onPressed: huespedesAsync.maybeWhen(
              data: (data) => data.isNotEmpty ? _imprimirPDF : null,
              orElse: () => null,
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Actualizar',
            onPressed: () => ref.invalidate(hostelHuespedesDiariosProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: huespedesAsync.when(
        data: (huespedes) {
          if (huespedes.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.hotel_outlined,
                    size: 64,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Sin huéspedes en el rango seleccionado',
                    style: TextStyle(
                      fontSize: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            );
          }
          return _buildBody(huespedes);
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 12),
                SelectableText(
                  'Error cargando reporte: $e',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () =>
                          ref.invalidate(hostelHuespedesDiariosProvider),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reintentar'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(
                              text: 'Error cargando reporte: $e\n$st'),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Error copiado al portapapeles'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copiar error'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Cuerpo con KPIs + lista de tarjetas por huésped.
  Widget _buildBody(List<HuespedDiario> huespedes) {
    final scheme = Theme.of(context).colorScheme;
    final ocupadas = huespedes.where((h) => h.estado == 'ocupada').length;
    final reservadas = huespedes.where((h) => h.estado == 'reservada').length;
    final anticipadas = huespedes.where((h) => h.entradaAnticipada).length;
    final totalCobrado =
        huespedes.fold<double>(0, (s, h) => s + h.totalCobradoTurno);

    return LayoutBuilder(
      builder: (context, constraints) {
        final esMobile = constraints.maxWidth < 700;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // KPIs del rango
              Row(
                children: [
                  _kpiCard(
                    context,
                    'Total',
                    '${huespedes.length}',
                    Icons.people_outline,
                    scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  _kpiCard(
                    context,
                    'Ocupadas',
                    '$ocupadas',
                    Icons.hotel,
                    appColor(context, 'success'),
                  ),
                  const SizedBox(width: 8),
                  _kpiCard(
                    context,
                    'Reservadas',
                    '$reservadas',
                    Icons.event_available,
                    appColor(context, 'warning'),
                  ),
                  const SizedBox(width: 8),
                  _kpiCard(
                    context,
                    'Anticipadas',
                    '$anticipadas',
                    Icons.access_time,
                    appColor(context, 'info'),
                  ),
                  const SizedBox(width: 8),
                  _kpiCard(
                    context,
                    'Cobrado',
                    '\$${totalCobrado.toStringAsFixed(0)}',
                    Icons.attach_money,
                    scheme.secondary,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Lista de tarjetas o tabla según el ancho de pantalla
              if (esMobile) ...[
                for (final h in huespedes) ...[
                  _huespedCard(h: h),
                  const SizedBox(height: 8),
                ],
              ] else ...[
                _buildTable(huespedes),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Tarjeta KPI simple.
  Widget _kpiCard(
    BuildContext context,
    String titulo,
    String valor,
    IconData icono,
    Color color,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(icono, size: 18, color: color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      valor,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                titulo,
                style: TextStyle(
                  fontSize: 10,
                  color: scheme.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tabla compacta para pantallas anchas (escritorio).
  Widget _buildTable(List<HuespedDiario> huespedes) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 1100),
        child: DataTable(
          columnSpacing: 12,
          headingRowColor: WidgetStateProperty.resolveWith(
            (states) => Theme.of(context).colorScheme.primaryContainer,
          ),
          columns: const [
            DataColumn(label: Text('Hab.')),
            DataColumn(label: Text('Huésped')),
            DataColumn(label: Text('Estado')),
            DataColumn(label: Text('Check-in')),
            DataColumn(label: Text('Salida 12:00')),
            DataColumn(label: Text('Entrega real')),
            DataColumn(label: Text('Entrada')),
            DataColumn(label: Text('Anticipada')),
            DataColumn(label: Text('Doc.')),
            DataColumn(label: Text('Teléfono')),
            DataColumn(label: Text('Nac.')),
            DataColumn(label: Text('Tipo')),
            DataColumn(label: Text('Mod.')),
            DataColumn(label: Text('Acomp.')),
            DataColumn(label: Text('Veh.')),
            DataColumn(label: Text('Grupo')),
          ],
          rows: huespedes.map((h) {
            return DataRow(
              cells: [
                DataCell(Text(h.habitacionNumero)),
                DataCell(
                  Text(
                    h.nombreCompleto,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                DataCell(
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: _estadoColor(h, context).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      h.estadoLabel,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: _estadoColor(h, context),
                      ),
                    ),
                  ),
                ),
                DataCell(Text(_fmtDate(h.fechaInicio))),
                DataCell(Text(_fmtTime(h.salidaOperativa))),
                DataCell(Text(
                  h.horaSalida != null ? _fmtTime(h.horaSalida!) : '-',
                )),
                DataCell(Text(
                  h.horaEntrada != null ? _fmtTime(h.horaEntrada!) : '-',
                )),
                DataCell(
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: h.entradaAnticipada
                          ? appColor(context, 'info').withValues(alpha: 0.12)
                          : null,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      h.entradaLabel.isEmpty ? '-' : h.entradaLabel,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: h.entradaAnticipada
                            ? appColor(context, 'info')
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                DataCell(Text(h.documento)),
                DataCell(Text(h.huespedTelefono ?? '')),
                DataCell(Text(h.huespedNacionalidad ?? '')),
                DataCell(Text(h.habitacionTipo)),
                DataCell(Text(h.modalidadLabel)),
                DataCell(Text(
                  h.acompanantes.length.toString(),
                )),
                DataCell(Text(
                  h.vehiculos.length.toString(),
                )),
                DataCell(Text(h.grupoNombre ?? '')),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  /// Tarjeta individual de huésped para pantallas móviles.
  Widget _huespedCard({required HuespedDiario h}) {
    final scheme = Theme.of(context).colorScheme;
    final estadoColor = _estadoColor(h, context);
    final tieneDeuda = h.saldoPendiente > 0.005;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: habitación + nombre + estado
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: estadoColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        blurRadius: 6,
                        color: estadoColor.withValues(alpha: 0.35),
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    h.habitacionNumero,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        h.nombreCompleto,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${h.habitacionTipo} · ${h.modalidadLabel}',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: estadoColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    h.estadoLabel,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: estadoColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Sección de fechas
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                _fechaChip(
                  context,
                  icon: Icons.login,
                  label: 'Entrada',
                  valor: h.horaEntrada != null
                      ? '${_fmtDate(h.fechaInicio)} ${_fmtTime(h.horaEntrada!)}'
                      : _fmtDate(h.fechaInicio),
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                _fechaChip(
                  context,
                  icon: Icons.schedule,
                  label: 'Salida (12:00)',
                  valor: _fmtTime(h.salidaOperativa),
                  color: appColor(context, 'info'),
                ),
                const SizedBox(width: 8),
                _fechaChip(
                  context,
                  icon: Icons.logout,
                  label: 'Entrega real',
                  valor: h.horaSalida != null ? _fmtTime(h.horaSalida!) : '-',
                  color: appColor(context, 'info'),
                ),
                const SizedBox(width: 8),
                if (tieneDeuda)
                  _fechaChip(
                    context,
                    icon: Icons.receipt_long,
                    label: 'Pendiente',
                    valor: '\$${h.saldoPendiente.toStringAsFixed(0)}',
                    color: scheme.error,
                  ),
              ],
            ),
          ),
          // Sección de anticipada y grupo
          if (h.entradaAnticipada || h.grupoNombre != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  if (h.entradaAnticipada)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color:
                            appColor(context, 'info').withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        h.entradaLabel,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: appColor(context, 'info'),
                        ),
                      ),
                    ),
                  if (h.entradaAnticipada && h.grupoNombre != null)
                    const SizedBox(width: 8),
                  if (h.grupoNombre != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.tertiary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Grupo: ${h.grupoNombre}',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.tertiary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const Spacer(),
                  if (h.acompanantes.isNotEmpty || h.vehiculos.isNotEmpty)
                    Text(
                      'Acomp: ${h.acompanantes.length} · Veh: ${h.vehiculos.length}',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          // Divider + notas
          if ((h.huespedNotas != null && h.huespedNotas!.isNotEmpty) ||
              (h.reservaNotas != null && h.reservaNotas!.isNotEmpty))
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (h.huespedNotas != null && h.huespedNotas!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Nota huésped: ${h.huespedNotas}',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (h.reservaNotas != null && h.reservaNotas!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Nota reserva: ${h.reservaNotas}',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  /// Chip de fecha/valor.
  Widget _fechaChip(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String valor,
    required Color color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color.withValues(alpha: 0.25),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
              Text(
                valor,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Color semántico por estado de la estancia.
  Color _estadoColor(HuespedDiario h, BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    switch (h.estado) {
      case 'ocupada':
        return appColor(context, 'success');
      case 'reservada':
        return appColor(context, 'warning');
      case 'finalizada':
        return scheme.onSurfaceVariant;
      case 'cancelada':
        return scheme.error;
      default:
        return scheme.primary;
    }
  }

  Future<void> _selectorFechaPersonalizado() async {
    final ahora = DateTime.now();
    final resultado = await showDateRangePicker(
      context: context,
      firstDate: DateTime(ahora.year - 2),
      lastDate: ahora.add(const Duration(days: 365)),
      initialDateRange: DateTimeRange(
        start: ref.read(hostelReporteRangoProvider).desde,
        end: ref.read(hostelReporteRangoProvider).hasta,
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
      ref.read(hostelReporteRangoProvider.notifier).state =
          ReporteRango(desde: resultado.start, hasta: resultado.end);
    }
  }

  Future<void> _exportarExcel() async {
    final huespedes = ref.read(hostelHuespedesDiariosProvider).value ?? [];
    if (huespedes.isEmpty) return;

    setState(() => _exportando = true);
    try {
      final rango = ref.read(hostelReporteRangoProvider);
      final filePath = await exportarHuespedesDiariosExcel(
        huespedes: huespedes,
        desde: rango.desde,
        hasta: rango.hasta,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Excel exportado: $filePath')),
      );
      // Abrir archivo automáticamente
      await OpenFile.open(filePath);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: SelectableText('Error exportando: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  Future<void> _imprimirPDF() async {
    final huespedes = ref.read(hostelHuespedesDiariosProvider).value ?? [];
    if (huespedes.isEmpty) return;

    final rango = ref.read(hostelReporteRangoProvider);
    await Printing.layoutPdf(
      onLayout: (format) async => _generarPDF(huespedes, format, rango),
      name:
          'huespedes_diarios_${_fmtFile(rango.desde)}_${_fmtFile(rango.hasta)}.pdf',
    );
  }

  Future<Uint8List> _generarPDF(List<HuespedDiario> huespedes,
      PdfPageFormat format, ReporteRango rango) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: format,
        margin: const pw.EdgeInsets.all(16),
        header: (context) => pw.Container(
          alignment: pw.Alignment.center,
          margin: const pw.EdgeInsets.only(bottom: 16),
          child: pw.Text(
            'Reporte Diario de Huéspedes\n${_fmt(rango.desde)} - ${_fmt(rango.hasta)}',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            textAlign: pw.TextAlign.center,
          ),
        ),
        build: (context) => [
          pw.Table.fromTextArray(
            headers: [
              'Check-in',
              'Check-out',
              'Entrada',
              'Salida 12:00',
              'Entrega real',
              'Anticipada',
              'Huésped',
              'Documento',
              'Teléfono',
              'Nac.',
              'Hab.',
              'Tipo',
              'Mod.',
              'Estado',
              'Acomp.',
              'Veh.',
              'Grupo',
              'Notas Huésped',
              'Notas Reserva',
            ],
            data: huespedes
                .map((h) => [
                      _fmtDate(h.fechaInicio),
                      _fmtDate(h.fechaFin),
                      h.horaEntrada != null ? _fmtTime(h.horaEntrada!) : '',
                      _fmtTime(h.salidaOperativa),
                      h.horaSalida != null ? _fmtTime(h.horaSalida!) : '',
                      h.entradaLabel,
                      h.nombreCompleto,
                      h.documento,
                      h.huespedTelefono ?? '',
                      h.huespedNacionalidad ?? '',
                      h.habitacionNumero,
                      h.habitacionTipo,
                      h.modalidadLabel,
                      h.estadoLabel,
                      h.acompanantes.map((a) => a.nombreCompleto).join(', '),
                      h.vehiculos.map((v) => v.placa).join(', '),
                      h.grupoNombre ?? '',
                      h.huespedNotas ?? '',
                      h.reservaNotas ?? '',
                    ])
                .toList(),
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 7,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal800),
            cellStyle: const pw.TextStyle(fontSize: 6),
            cellAlignment: pw.Alignment.centerLeft,
            columnWidths: {
              0: const pw.FixedColumnWidth(45),
              1: const pw.FixedColumnWidth(45),
              2: const pw.FixedColumnWidth(35),
              3: const pw.FixedColumnWidth(35),
              4: const pw.FlexColumnWidth(2),
              5: const pw.FlexColumnWidth(1.5),
              6: const pw.FlexColumnWidth(1),
              7: const pw.FixedColumnWidth(30),
              8: const pw.FlexColumnWidth(1),
              9: const pw.FlexColumnWidth(1),
              10: const pw.FlexColumnWidth(1),
              11: const pw.FlexColumnWidth(1),
              12: const pw.FlexColumnWidth(1.5),
              13: const pw.FlexColumnWidth(1),
              14: const pw.FlexColumnWidth(1),
              15: const pw.FlexColumnWidth(1.5),
              16: const pw.FlexColumnWidth(1.5),
              17: const pw.FlexColumnWidth(1.5),
            },
          ),
        ],
      ),
    );

    return pdf.save();
  }

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _fmtDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _fmtTime(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _fmtFile(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
}
