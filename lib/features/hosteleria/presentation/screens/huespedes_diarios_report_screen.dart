import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_file/open_file.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../data/hostel_excel_export.dart';
import '../../data/hostel_reporte_providers.dart';
import '../../data/hostel_reporte_repository.dart';

/// Pantalla del reporte diario de huéspedes con exportación a Excel e impresión.
class HuespedesDiariosReportScreen extends ConsumerStatefulWidget {
  const HuespedesDiariosReportScreen({super.key});

  @override
  ConsumerState<HuespedesDiariosReportScreen> createState() =>
      _HuespedesDiariosReportScreenState();
}

class _HuespedesDiariosReportScreenState
    extends ConsumerState<HuespedesDiariosReportScreen> {
  DateTime _desde = DateTime.now().subtract(const Duration(days: 30));
  DateTime _hasta = DateTime.now();
  bool _exportando = false;

  @override
  Widget build(BuildContext context) {
    final huespedesAsync = ref.watch(hostelHuespedesDiariosProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Huéspedes Diarios'),
        actions: [
          // Selector de rango
          PopupMenuButton<ReporteRango>(
            tooltip: 'Rango predefinido',
            icon: const Icon(Icons.date_range),
            onSelected: (r) => ref.read(hostelReporteRangoProvider.notifier).state = r,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: null,
                child: Text('Rangos rápidos'),
                enabled: false,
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
            message: '${_fmt(_desde)} - ${_fmt(_hasta)}',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: Text(
                  '${_fmt(_desde)} - ${_fmt(_hasta)}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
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
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
              const SizedBox(height: 12),
              Text('Error cargando reporte: $e', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => ref.invalidate(hostelHuespedesDiariosProvider),
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
        data: (huespedes) {
          if (huespedes.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.hotel_outlined, size: 64, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 16),
                  Text('Sin huéspedes en el rango seleccionado',
                      style: TextStyle(fontSize: 16, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                ],
              ),
            );
          }
          return _buildTabla(huespedes);
        },
      ),
    );
  }

  Widget _buildTabla(List<HuespedDiario> huespedes) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.vertical,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                columnSpacing: 12,
                headingRowColor: WidgetStateProperty.resolveWith(
                  (states) => Theme.of(context).colorScheme.primaryContainer,
                ),
                columns: const [
                  DataColumn(label: Text('Check-in')),
                  DataColumn(label: Text('Check-out')),
                  DataColumn(label: Text('Entrada')),
                  DataColumn(label: Text('Salida (12:00)')),
                  DataColumn(label: Text('Entrega real')),
                  DataColumn(label: Text('Anticipada')),
                  DataColumn(label: Text('Huésped')),
                  DataColumn(label: Text('Documento')),
                  DataColumn(label: Text('Teléfono')),
                  DataColumn(label: Text('Nacionalidad')),
                  DataColumn(label: Text('Hab.')),
                  DataColumn(label: Text('Tipo')),
                  DataColumn(label: Text('Modalidad')),
                  DataColumn(label: Text('Estado')),
                  DataColumn(label: Text('Acompañantes')),
                  DataColumn(label: Text('Vehículos')),
                  DataColumn(label: Text('Grupo')),
                  DataColumn(label: Text('Notas Huésped')),
                  DataColumn(label: Text('Notas Reserva')),
                ],
                rows: huespedes.map((h) {
                  return DataRow(
                    cells: [
                      DataCell(Text(_fmtDate(h.fechaInicio))),
                      DataCell(Text(_fmtDate(h.fechaFin))),
                      DataCell(Text(h.horaEntrada != null ? _fmtTime(h.horaEntrada!) : '')),
                      DataCell(Text(_fmtTime(h.salidaOperativa))),
                      DataCell(Text(h.horaSalida != null ? _fmtTime(h.horaSalida!) : '')),
                      DataCell(Text(h.entradaLabel)),
                      DataCell(Text(h.nombreCompleto)),
                      DataCell(Text(h.documento)),
                      DataCell(Text(h.huespedTelefono ?? '')),
                      DataCell(Text(h.huespedNacionalidad ?? '')),
                      DataCell(Text(h.habitacionNumero)),
                      DataCell(Text(h.habitacionTipo)),
                      DataCell(Text(h.modalidadLabel)),
                      DataCell(Text(h.estadoLabel)),
                      DataCell(Text(h.acompanantes.map((a) => a.nombreCompleto).join(', '))),
                      DataCell(Text(h.vehiculos.map((v) => v.placa).join(', '))),
                      DataCell(Text(h.grupoNombre ?? '')),
                      DataCell(Text(h.huespedNotas ?? '')),
                      DataCell(Text(h.reservaNotas ?? '')),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _selectorFechaPersonalizado() async {
    final ahora = DateTime.now();
    final resultado = await showDateRangePicker(
      context: context,
      firstDate: DateTime(ahora.year - 2),
      lastDate: ahora.add(const Duration(days: 365)),
      initialDateRange: DateTimeRange(start: _desde, end: _hasta),
      locale: const Locale('es', 'ES'),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: Theme.of(context).colorScheme),
        child: child!,
      ),
    );
    if (resultado != null && mounted) {
      setState(() {
        _desde = resultado.start;
        _hasta = resultado.end;
      });
      ref.read(hostelReporteRangoProvider.notifier).state =
          ReporteRango(desde: resultado.start, hasta: resultado.end);
    }
  }

  Future<void> _exportarExcel() async {
    final huespedes = ref.read(hostelHuespedesDiariosProvider).value ?? [];
    if (huespedes.isEmpty) return;

    setState(() => _exportando = true);
    try {
      final filePath = await exportarHuespedesDiariosExcel(
        huespedes: huespedes,
        desde: _desde,
        hasta: _hasta,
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
        SnackBar(content: Text('Error exportando: $e'), backgroundColor: Theme.of(context).colorScheme.error),
      );
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  Future<void> _imprimirPDF() async {
    final huespedes = ref.read(hostelHuespedesDiariosProvider).value ?? [];
    if (huespedes.isEmpty) return;

    await Printing.layoutPdf(
      onLayout: (format) async => _generarPDF(huespedes, format),
      name: 'huespedes_diarios_${_fmtFile(_desde)}_${_fmtFile(_hasta)}.pdf',
    );
  }

  Future<Uint8List> _generarPDF(List<HuespedDiario> huespedes, PdfPageFormat format) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: format,
        margin: const pw.EdgeInsets.all(16),
        header: (context) => pw.Container(
          alignment: pw.Alignment.center,
          margin: const pw.EdgeInsets.only(bottom: 16),
          child: pw.Text(
            'Reporte Diario de Huéspedes\n${_fmt(_desde)} - ${_fmt(_hasta)}',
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
              'Vehíc.',
              'Grupo',
              'Notas Huésped',
              'Notas Reserva',
            ],
            data: huespedes.map((h) => [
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
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 7, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.teal800),
            cellStyle: pw.TextStyle(fontSize: 6),
            cellAlignment: pw.Alignment.centerLeft,
            columnWidths: {
              0: const pw.FixedColumnWidth(45),
              1: const pw.FixedColumnWidth(45),
              2: const pw.FixedColumnWidth(35),
              3: const pw.FixedColumnWidth(35),
              4: const pw.FlexColumnWidth(2),
              5: const pw.FlexColumnWidth(1.5),
              6: const pw.FlexColumnWidth(1.5),
              7: const pw.FlexColumnWidth(1),
              8: const pw.FixedColumnWidth(30),
              9: const pw.FlexColumnWidth(1),
              10: const pw.FlexColumnWidth(1),
              11: const pw.FlexColumnWidth(1),
              12: const pw.FlexColumnWidth(1.5),
              13: const pw.FlexColumnWidth(1),
              14: const pw.FlexColumnWidth(1),
              15: const pw.FlexColumnWidth(1.5),
              16: const pw.FlexColumnWidth(1.5),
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