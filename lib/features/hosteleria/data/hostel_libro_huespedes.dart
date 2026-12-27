/// Texto del Libro Oficial de Registro de Entrada y Salida de Huéspedes
/// conforme al formato del INMV (Instituto Nacional de Migración de Venezuela).
library;

import '../../../core/models/hosteleria_models.dart';

/// Texto del libro de huéspedes para el día [fecha].
///
/// Formato compatible con las exigencias del INMV para el libro electrónico
/// de registros de estancias de no residentes.
///
/// [huespedesDiarios] son las estancias del día (incluyendo titulares y
/// acompañantes). Se generan filas para check-in y check-out.
String hostelLibroHuespedesTexto(
  List<HostelReservaConDetalles> huespedesDiarios,
  DateTime fecha,
) {
  final sb = StringBuffer();

  // Cabecera del libro (título oficial)
  sb.writeln(
      '╔══════════════════════════════════════════════════════════════════════════════╗');
  sb.writeln(
      '║                    LIBRO OFICIAL DE REGISTRO DE HUESPEDES                    ║');
  sb.writeln(
      '║                         ENTRADA Y SALIDA DE HUESPEDES                        ║');
  sb.writeln(
      '║                              Instituto Nacional de Migración                 ║');
  sb.writeln(
      '╠══════════════════════════════════════════════════════════════════════════════╣');
  sb.writeln(
      '║ FECHA: ${'_${fecha.day.toString().padLeft(2, '0')}/${(fecha.month).toString().padLeft(2, '0')}/${fecha.year}'.padLeft(76)} ║');
  sb.writeln(
      '╚══════════════════════════════════════════════════════════════════════════════╝');
  sb.writeln('');

  if (huespedesDiarios.isEmpty) {
    sb.writeln(
        '╔══════════════════════════════════════════════════════════════════════════════╗');
    sb.writeln(
        '║                              SIN REGISTROS HOY                               ║');
    sb.writeln(
        '╚══════════════════════════════════════════════════════════════════════════════╝');
    return sb.toString();
  }

  // Ordenar por habitación y hora de ingreso
  final ordenados = List.of(huespedesDiarios)
    ..sort((a, b) {
      final cmpHab =
          (a.habitacionNumero ?? '').compareTo(b.habitacionNumero ?? '');
      if (cmpHab != 0) return cmpHab;
      final aIng = a.horaEntrada ?? a.fechaIngreso;
      final bIng = b.horaEntrada ?? b.fechaIngreso;
      return aIng.compareTo(bIng);
    });

  int fila = 1;
  for (final r in ordenados) {
    // Titular
    sb.writeln(
        '┌──────────────────────────────────────────────────────────────────────────────┐');
    sb.writeln(
        '│ FILA ${fila.toString().padLeft(3)} │ HUESPED: ${r.huespedNombreCompleto.padRight(58)} │');
    sb.writeln(
        '├──────────────────────────────────────────────────────────────────────────────┤');
    sb.writeln(
        '│ TIPO DOC: ${(r.huespedTipoDocumento ?? 'N/A').padRight(10)} │ N° DOC: ${(r.huespedNumeroDocumento ?? 'N/A').padRight(37)} │');
    sb.writeln(
        '║ NACIONALIDAD: ${(r.nacionalidad ?? 'N/A').padRight(14)} │ PROCEDENCIA: ${(r.procedencia ?? 'N/A').padRight(14)}${' ' * 17}║');
    sb.writeln('║ DESTINO: ${(r.destino ?? 'N/A').padRight(66)}║');
    sb.writeln(
        '│ HAB.: ${(r.habitacionNumero ?? '').padRight(8)} │ ING. ${r.fechaIngresoFormatted.padRight(9)} ${r.horaEntradaFormatted.padRight(7)} │');
    sb.writeln(
        '│ SAL. ${r.fechaSalidaFormatted.padRight(9)} ${r.horaSalidaFormatted.padRight(7)} │ PER: ${r.personas.toString().padRight(18)} │');
    if (r.grupoNombre != null && r.grupoNombre!.isNotEmpty) {
      sb.writeln('│ GRUPO: ${r.grupoNombre!.padRight(46)} │');
    }
    sb.writeln(
        '└──────────────────────────────────────────────────────────────────────────────┘');
    sb.writeln('');
    fila++;

    // Acompañantes
    for (final a in r.acompanantes) {
      sb.writeln(
          '┌──────────────────────────────────────────────────────────────────────────────┐');
      sb.writeln(
          '│ FILA ${fila.toString().padLeft(3)} │ ACOMPAÑANTE: ${a.nombreCompleto.padRight(49)} │');
      sb.writeln(
          '├──────────────────────────────────────────────────────────────────────────────┤');
      sb.writeln(
          '│ TIPO DOC: ${(a.tipoDocumento ?? 'N/A').padRight(10)} │ N° DOC: ${(a.numeroDocumento ?? 'N/A').padRight(37)} │');
      sb.writeln(
          '║ NACIONALIDAD: ${'N/A'.padRight(14)} │ PROCEDENCIA: ${'N/A'.padRight(14)}${' ' * 17}║');
      sb.writeln('║ DESTINO: ${'N/A'.padRight(66)}║');
      sb.writeln(
          '│ HAB.: ${(r.habitacionNumero ?? '').padRight(8)} │ ING. SAME AS TITULAR │');
      sb.writeln(
          '└──────────────────────────────────────────────────────────────────────────────┘');
      sb.writeln('');
      fila++;
    }
  }

  return sb.toString();
}

// -------------------------------------------------------------------
// Modelos auxiliares para el libro de huéspedes (INMV)
// -------------------------------------------------------------------

/// Acompañante en el reporte del libro.
class AcompanteDetalle {
  const AcompanteDetalle({
    required this.nombre,
    required this.apellido,
    this.tipoDocumento,
    this.numeroDocumento,
  });

  final String nombre;
  final String? apellido;
  final String? tipoDocumento;
  final String? numeroDocumento;

  String get nombreCompleto => [nombre, apellido]
      .where((s) => s != null && s.trim().isNotEmpty)
      .join(' ');
}

/// Extensión para obtener el nombre completo del huésped y formato de fechas.
extension HostelReservaConDetallesExt on HostelReservaConDetalles {
  String get huespedNombreCompleto => [huespedNombre, huespedApellido]
      .where((s) => s != null && s.trim().isNotEmpty)
      .join(' ');

  String get fechaIngresoFormatted =>
      '${fechaIngreso.day.toString().padLeft(2, '0')}/${fechaIngreso.month.toString().padLeft(2, '0')}/${fechaIngreso.year}';

  String get fechaSalidaFormatted =>
      '${fechaSalida.day.toString().padLeft(2, '0')}/${fechaSalida.month.toString().padLeft(2, '0')}/${fechaSalida.year}';

  String get horaEntradaFormatted =>
      '${(horaEntrada ?? fechaIngreso).hour.toString().padLeft(2, '0')}:${(horaEntrada ?? fechaIngreso).minute.toString().padLeft(2, '0')}';

  String get horaSalidaFormatted =>
      '${(horaSalida ?? fechaSalida).hour.toString().padLeft(2, '0')}:${(horaSalida ?? fechaSalida).minute.toString().padLeft(2, '0')}';
}

/// Modelo extendido con datos de acompañantes para el reporte del libro.
class HostelReservaConDetalles extends HostelReserva {
  const HostelReservaConDetalles({
    required super.id,
    required super.habitacionId,
    required super.huespedId,
    required super.fechaIngreso,
    required super.fechaSalida,
    required super.estado,
    required super.horaEntrada,
    required super.horaSalida,
    required super.modalidad,
    super.bloqueHoras,
    super.horaLimite,
    required super.huespedNombre,
    required super.habitacionNumero,
    this.nacionalidad,
    this.procedencia,
    this.destino,
    this.huespedApellido,
    this.huespedTipoDocumento,
    this.huespedNumeroDocumento,
    super.grupoNombre,
    required this.personas,
    required this.acompanantes,
  });

  final String? huespedApellido;
  final String? huespedTipoDocumento;
  final String? huespedNumeroDocumento;
  final String? nacionalidad;
  final String? procedencia;
  final String? destino;
  final int personas; // Total titular + acompañantes
  final List<AcompanteDetalle> acompanantes;

  /// Crea una copia con los campos adicionales.
  factory HostelReservaConDetalles.fromMap(
    Map<String, dynamic> m, {
    List<AcompanteDetalle> acompanantes = const [],
  }) {
    return HostelReservaConDetalles(
      id: (m['id'] as int?) ?? (m['reserva_id'] as int?) ?? 0,
      habitacionId: (m['habitacion_id'] as int?) ??
          int.tryParse(m['habitacion_numero'] as String? ?? '') ??
          0,
      huespedId: (m['huesped_id'] as int?) ?? (m['id'] as int?) ?? 0,
      fechaIngreso: DateTime.parse(
          m['fecha_inicio'] as String? ?? DateTime.now().toIso8601String()).toLocal(),
      fechaSalida: DateTime.parse(
          m['fecha_fin'] as String? ?? DateTime.now().toIso8601String()).toLocal(),
      estado: m['estado'] != null
          ? HostelReservaEstado.fromDb(m['estado'] as String)
          : HostelReservaEstado.reservada,
      horaEntrada: m['hora_entrada'] == null
          ? null
          : DateTime.parse(m['hora_entrada'] as String).toLocal(),
      horaSalida: m['hora_salida'] == null
          ? null
          : DateTime.parse(m['hora_salida'] as String).toLocal(),
      modalidad: ModalidadEstancia.fromDb(m['modalidad'] as String? ?? 'noche'),
      bloqueHoras: (m['bloque_horas'] as num?)?.toInt(),
      horaLimite: m['hora_limite'] == null
          ? null
          : DateTime.parse(m['hora_limite'] as String).toLocal(),
      huespedNombre: m['huesped_nombre'] as String? ?? '',
      habitacionNumero: m['habitacion_numero'] as String? ?? '',
      huespedApellido: m['apellido'] as String?,
      huespedTipoDocumento: m['tipo_documento'] as String?,
      huespedNumeroDocumento: m['numero_documento'] as String?,
      grupoNombre: m['grupo_nombre'] as String?,
      nacionalidad: m['nacionalidad'] as String?,
      procedencia: m['procedencia'] as String?,
      destino: m['destino'] as String?,
      personas: (m['personas'] as num?)?.toInt() ?? 1,
      acompanantes: acompanantes,
    );
  }
}
