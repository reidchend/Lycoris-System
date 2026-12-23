/// Exportación de reportes de Hostelería a Excel.
library;

import 'dart:io';
import 'dart:ui' as ui;
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'hostel_reporte_repository.dart';

// Helper para crear ExcelColor desde color hex string
ExcelColor _hexToExcelColor(String hex) {
  final color = ui.Color(int.parse(hex.replaceFirst('#', '0xFF')));
  return ExcelColor.fromInt(color.toARGB32());
}

/// Exporta el reporte de huéspedes diarios a un archivo Excel.
///
/// Retorna la ruta del archivo generado.
Future<String> exportarHuespedesDiariosExcel({
  required List<HuespedDiario> huespedes,
  required DateTime desde,
  required DateTime hasta,
}) async {
  final excel = Excel.createExcel();
  final sheet = excel['Huéspedes Diarios'];

  // Estilos - usar helper para convertir hex a ExcelColor
  final headerStyle = CellStyle(
    bold: true,
    backgroundColorHex: _hexToExcelColor('#00695C'),
    fontColorHex: _hexToExcelColor('#FFFFFF'),
    horizontalAlign: HorizontalAlign.Center,
    verticalAlign: VerticalAlign.Center,
  );

  final dataStyle = CellStyle(
    horizontalAlign: HorizontalAlign.Left,
    verticalAlign: VerticalAlign.Center,
  );

  final dateStyle = CellStyle(
    horizontalAlign: HorizontalAlign.Center,
    verticalAlign: VerticalAlign.Center,
  );

  // Título del reporte
  sheet.merge(CellIndex.indexByString('A1'), CellIndex.indexByString('R1'));
  sheet.cell(CellIndex.indexByString('A1')).value = TextCellValue(
    'Reporte Diario de Huéspedes - ${_fmt(desde)} a ${_fmt(hasta)}',
  );
  sheet.cell(CellIndex.indexByString('A1')).cellStyle = CellStyle(
    bold: true,
    fontSize: 16,
    horizontalAlign: HorizontalAlign.Center,
  );

  // Encabezados
  final headers = [
    'Fecha Check-in',
    'Fecha Check-out',
    'Hora Entrada',
    'Salida operativa',
    'Hora entrega real',
    'Entrada',
    'Huésped',
    'Documento',
    'Teléfono',
    'Nacionalidad',
    'Habitación',
    'Tipo Hab.',
    'Modalidad',
    'Estado',
    'Acompañantes',
    'Vehículos',
    'Grupo',
    'Notas Huésped',
    'Notas Reserva',
  ];

  for (var i = 0; i < headers.length; i++) {
    final cell =
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 2));
    cell.value = TextCellValue(headers[i]);
    cell.cellStyle = headerStyle;
  }

  // Datos
  for (var row = 0; row < huespedes.length; row++) {
    final h = huespedes[row];
    final r = row + 3; // Excel rows are 1-indexed, row 1=title, row 2=headers

    final values = [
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
    ];

    for (var col = 0; col < values.length; col++) {
      final cell =
          sheet.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: r));
      cell.value = TextCellValue(values[col]);
      cell.cellStyle = col <= 1 ? dateStyle : dataStyle;
    }
  }

  // Ajustar anchos de columna
  for (var i = 0; i < headers.length; i++) {
    sheet.setColumnWidth(i, 18);
  }

  // Guardar archivo
  final dir = await getApplicationDocumentsDirectory();
  final fileName =
      'huespedes_diarios_${_fmtFile(desde)}_${_fmtFile(hasta)}_${DateTime.now().millisecondsSinceEpoch}.xlsx';
  final file = File('${dir.path}/$fileName');
  final bytes = excel.encode();
  if (bytes == null) throw Exception('Error generando Excel');
  await file.writeAsBytes(bytes);
  return file.path;
}

/// Exporta cualquier lista de datos genérica a Excel (para otros reportes).
Future<String> exportarGenericoExcel({
  required String nombreHoja,
  required String titulo,
  required List<String> encabezados,
  required List<List<String>> filas,
}) async {
  final excel = Excel.createExcel();
  final sheet = excel[nombreHoja];

  final headerStyle = CellStyle(
    bold: true,
    backgroundColorHex: _hexToExcelColor('#00695C'),
    fontColorHex: _hexToExcelColor('#FFFFFF'),
    horizontalAlign: HorizontalAlign.Center,
    verticalAlign: VerticalAlign.Center,
  );

  final dataStyle = CellStyle(
    horizontalAlign: HorizontalAlign.Left,
    verticalAlign: VerticalAlign.Center,
  );

  // Título
  sheet.merge(CellIndex.indexByString('A1'),
      CellIndex.indexByString('${_colLetter(encabezados.length - 1)}1'));
  sheet.cell(CellIndex.indexByString('A1')).value = TextCellValue(titulo);
  sheet.cell(CellIndex.indexByString('A1')).cellStyle = CellStyle(
    bold: true,
    fontSize: 16,
    horizontalAlign: HorizontalAlign.Center,
  );

  // Encabezados
  for (var i = 0; i < encabezados.length; i++) {
    final cell =
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 2));
    cell.value = TextCellValue(encabezados[i]);
    cell.cellStyle = headerStyle;
  }

  // Datos
  for (var row = 0; row < filas.length; row++) {
    final r = row + 3;
    for (var col = 0; col < filas[row].length; col++) {
      final cell =
          sheet.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: r));
      cell.value = TextCellValue(filas[row][col]);
      cell.cellStyle = dataStyle;
    }
  }

  // Anchos
  for (var i = 0; i < encabezados.length; i++) {
    sheet.setColumnWidth(i, 18);
  }

  final dir = await getApplicationDocumentsDirectory();
  final fileName =
      '${nombreHoja.toLowerCase().replaceAll(' ', '_')}_${DateTime.now().millisecondsSinceEpoch}.xlsx';
  final file = File('${dir.path}/$fileName');
  final bytes = excel.encode();
  if (bytes == null) throw Exception('Error generando Excel');
  await file.writeAsBytes(bytes);
  return file.path;
}

String _fmt(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _fmtFile(DateTime d) =>
    '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

String _fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _fmtTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _colLetter(int col) {
  if (col < 26) return String.fromCharCode(65 + col);
  return String.fromCharCode(65 + (col / 26).floor() - 1) +
      String.fromCharCode(65 + (col % 26));
}
