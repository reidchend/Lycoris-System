/// Modelos del módulo Hostelería (Lycoris Hosteleria).
///
/// Las habitaciones se leen de `habitaciones` (las del POS); hostelería
/// agrega sus propias entidades: huéspedes, reservas/estancias, las personas
/// que ocupan la habitación y los vehículos asociados.
library;

import 'habitacion_models.dart';

/// Tipos de documento de identidad admitidos.
abstract final class DocumentoTipo {
  static const cedula = 'cedula';
  static const pasaporte = 'pasaporte';
  static const otro = 'otro';

  static const opciones = [cedula, pasaporte, otro];

  static String label(String? v) => switch (v) {
        pasaporte => 'Pasaporte',
        otro => 'Otro',
        _ => 'Cédula',
      };
}

/// Estados civiles (lista fija).
abstract final class EstadoCivil {
  static const soltero = 'Soltero/a';
  static const casado = 'Casado/a';
  static const divorciado = 'Divorciado/a';
  static const viudo = 'Viudo/a';
  static const unionLibre = 'Unión libre';

  static const opciones = [soltero, casado, divorciado, viudo, unionLibre];
}

class HostelHuesped {
  const HostelHuesped({
    required this.id,
    required this.nombre,
    this.apellido,
    this.tipoDocumento,
    this.numeroDocumento,
    this.fechaNacimiento,
    this.estadoCivil,
    this.nacionalidad,
    this.profesion,
    this.procedencia,
    this.destino,
    this.telefono,
    this.correo,
    this.notas,
    this.cedula,
    this.creadoEn,
    this.updatedAt,
  });

  final int id;
  final String nombre;
  final String? apellido;
  final String? tipoDocumento;
  final String? numeroDocumento;
  final DateTime? fechaNacimiento;
  final String? estadoCivil;
  final String? nacionalidad;
  final String? profesion;
  final String? procedencia;
  final String? destino;
  final String? telefono;
  final String? correo;
  final String? notas;

  /// Legado: columna `cedula` anterior al documento genérico.
  final String? cedula;
  final DateTime? creadoEn;
  final DateTime? updatedAt;

  String get nombreCompleto => [nombre, apellido]
      .where((s) => s != null && s.trim().isNotEmpty)
      .join(' ');

  /// Documento mostrable (nuevo o legado).
  String? get documento =>
      (numeroDocumento != null && numeroDocumento!.isNotEmpty)
          ? numeroDocumento
          : cedula;

  factory HostelHuesped.fromMap(Map<String, dynamic> m) => HostelHuesped(
        id: m['id'] as int,
        nombre: m['nombre'] as String,
        apellido: m['apellido'] as String?,
        tipoDocumento: m['tipo_documento'] as String?,
        numeroDocumento: m['numero_documento'] as String?,
        fechaNacimiento: _parseDate(m['fecha_nacimiento']),
        estadoCivil: m['estado_civil'] as String?,
        nacionalidad: m['nacionalidad'] as String?,
        profesion: m['profesion'] as String?,
        procedencia: m['procedencia'] as String?,
        destino: m['destino'] as String?,
        telefono: m['telefono'] as String?,
        correo: m['correo'] as String?,
        notas: m['notas'] as String?,
        cedula: m['cedula'] as String?,
        creadoEn: _parseDt(m['creado_en']),
        updatedAt: _parseDt(m['updated_at']),
      );

  Map<String, dynamic> toMap() => {
        if (id > 0) 'id': id,
        'nombre': nombre,
        'apellido': apellido,
        'tipo_documento': tipoDocumento,
        'numero_documento': numeroDocumento,
        'fecha_nacimiento': _formatDateSql(fechaNacimiento),
        'estado_civil': estadoCivil,
        'nacionalidad': nacionalidad,
        'profesion': profesion,
        'procedencia': procedencia,
        'destino': destino,
        'telefono': telefono,
        'correo': correo,
        'notas': notas,
        'cedula': cedula,
      };

  static String? _formatDateSql(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString())?.toLocal();
  }

  static DateTime? _parseDt(dynamic v) => _parseDate(v);
}

/// Estado de una reserva/estancia.
enum HostelReservaEstado {
  reservada,
  ocupada,
  cancelada,
  finalizada;

  static HostelReservaEstado fromDb(String v) => switch (v) {
        'ocupada' => HostelReservaEstado.ocupada,
        'cancelada' => HostelReservaEstado.cancelada,
        'finalizada' => HostelReservaEstado.finalizada,
        _ => HostelReservaEstado.reservada,
      };

  String toDb() => name;
}

/// Modalidad de alquiler de una estancia.
enum ModalidadEstancia {
  /// Alquiler por noche (tarifa diaria).
  noche,

  /// Alquiler por bloque de horas ("Operativa" OP, típico 3 h).
  horas;

  static ModalidadEstancia fromDb(String? v) =>
      v == 'horas' ? ModalidadEstancia.horas : ModalidadEstancia.noche;

  String toDb() => name;

  String get label =>
      this == ModalidadEstancia.horas ? 'Por horas (OP)' : 'Por noche';
}

class HostelReserva {
  const HostelReserva({
    required this.id,
    required this.habitacionId,
    required this.huespedId,
    required this.fechaIngreso,
    required this.fechaSalida,
    required this.estado,
    this.horaEntrada,
    this.horaSalida,
    this.modalidad = ModalidadEstancia.noche,
    this.bloqueHoras,
    this.horaLimite,
    this.huespedNombre,
    this.habitacionNumero,
    this.grupoId,
    this.grupoNombre,
    this.grupoColor,
    this.notas,
    this.creadoEn,
    this.updatedAt,
    this.personasAlojadas,
    this.entradaAnticipada = false,
    this.cargoAnticipada = 0,
    this.excepcionAnticipada = false,
    this.colchonAdicional = false,
  });

  final int id;
  final int habitacionId;
  final int huespedId;

  /// Grupo al que pertenece la estancia (empresa/grupo de habitaciones).
  final int? grupoId;

  /// Nombre del grupo (desnormalizado, opcional) para mostrarlo en el grid.
  final String? grupoNombre;

  /// Color del grupo (hex) para la franja visual del grid.
  final String? grupoColor;

  /// Fecha de ingreso (check-in).
  final DateTime fechaIngreso;

  /// Fecha de salida (check-out).
  final DateTime fechaSalida;
  final HostelReservaEstado estado;

  /// Momento real del check-in / check-out.
  final DateTime? horaEntrada;
  final DateTime? horaSalida;

  /// Modalidad de alquiler (noche u horas) y bloque en horas para OP.
  final ModalidadEstancia modalidad;
  final int? bloqueHoras;

  /// Salida prevista para estancias por horas (check-in + bloque).
  final DateTime? horaLimite;

  /// Nombres desnormalizados para tarjetas/listados (se llenan en queries
  /// con join cuando están disponibles).
  final String? huespedNombre;
  final String? habitacionNumero;
  final String? notas;
  final DateTime? creadoEn;
  final DateTime? updatedAt;

  /// Cantidad de personas registradas en la estancia (titular + acompañantes).
  /// Se llena en consultas que incluyen el subquery `personas_alojadas`.
  final int? personasAlojadas;

  /// Entrada anticipada aceptada (llegada entre 06:00 y 12:00) con salida al
  /// día siguiente a las 12:00. El cargo se guarda para auditoría y reportes;
  /// [excepcionAnticipada] permite conservar la salida sin cobrar el extra.
  final bool entradaAnticipada;
  final double cargoAnticipada;
  final bool excepcionAnticipada;

  /// Colchón adicional (cargo extra de 10$). Se aplica en check-in y renovación.
  final bool colchonAdicional;

  /// Salida operativa de la estancia: siempre a las 12:00 del día de salida.
  DateTime get salidaOperativa =>
      DateTime(fechaSalida.year, fechaSalida.month, fechaSalida.day, 12);

  /// Una reserva ocupa la habitación si no está cancelada/finalizada.
  bool get ocupaHabitacion =>
      estado == HostelReservaEstado.reservada ||
      estado == HostelReservaEstado.ocupada;

  /// `true` si la estancia se creó directamente con check-in, sin reserva
  /// previa. En ese caso el registro nace con `creado_en` igual a `hora_entrada`.
  bool get esCheckinDirecto =>
      creadoEn != null &&
      horaEntrada != null &&
      creadoEn!.isAtSameMomentAs(horaEntrada!);

  /// `true` si el día de [dia] cae dentro del rango de la estancia (por fecha,
  /// sin comparar horas). Permite que una reserva para mañana no se marque hoy.
  bool cubreDia(DateTime dia) {
    final d = DateTime(dia.year, dia.month, dia.day);
    final inicio =
        DateTime(fechaIngreso.year, fechaIngreso.month, fechaIngreso.day);
    final fin = DateTime(fechaSalida.year, fechaSalida.month, fechaSalida.day);
    return !d.isBefore(inicio) && !d.isAfter(fin);
  }

  bool get esPorHoras => modalidad == ModalidadEstancia.horas;

  /// Minutos que faltan para la hora límite (negativo si ya venció).
  int? minutosRestantes([DateTime? ahora]) {
    final limite = horaLimite;
    if (limite == null) return null;
    return limite.difference(ahora ?? DateTime.now()).inMinutes;
  }

  /// Etiqueta corta de la modalidad (ej: "OP 3 h" o "Noche").
  String get modalidadLabel {
    if (!esPorHoras) return 'Noche';
    return 'OP ${bloqueHoras ?? 3} h';
  }

  factory HostelReserva.fromMap(Map<String, dynamic> m) => HostelReserva(
        id: m['id'] as int,
        habitacionId: m['habitacion_id'] as int,
        huespedId: m['huesped_id'] as int,
        fechaIngreso: _parseDate(m['fecha_inicio']) ?? DateTime.now(),
        fechaSalida: _parseDate(m['fecha_fin']) ?? DateTime.now(),
        estado: HostelReservaEstado.fromDb(m['estado'] as String),
        horaEntrada: _parseDate(m['hora_entrada']),
        horaSalida: _parseDate(m['hora_salida']),
        modalidad: ModalidadEstancia.fromDb(m['modalidad'] as String?),
        bloqueHoras: m['bloque_horas'] as int?,
        horaLimite: _parseDate(m['hora_limite']),
        huespedNombre: m['huesped_nombre'] as String?,
        habitacionNumero: m['habitacion_numero'] as String?,
        grupoId: (m['grupo_id'] as num?)?.toInt(),
        grupoNombre: m['grupo_nombre'] as String?,
        grupoColor: m['grupo_color'] as String?,
        notas: m['notas'] as String?,
        creadoEn: _parseDt(m['creado_en']),
        updatedAt: _parseDt(m['updated_at']),
        personasAlojadas: (m['personas_alojadas'] as num?)?.toInt(),
        entradaAnticipada: (m['entrada_anticipada'] as num?) == 1,
        cargoAnticipada: (m['cargo_anticipada'] as num?)?.toDouble() ?? 0,
        excepcionAnticipada: (m['excepcion_anticipada'] as num?) == 1,
        colchonAdicional: (m['colchon_adicional'] as num?) == 1,
      );

  Map<String, dynamic> toMap() => {
        if (id > 0) 'id': id,
        'habitacion_id': habitacionId,
        'huesped_id': huespedId,
        'fecha_inicio': _formatDateSql(fechaIngreso),
        'fecha_fin': _formatDateSql(fechaSalida),
        'estado': estado.toDb(),
        'modalidad': modalidad.toDb(),
        'bloque_horas': bloqueHoras,
        'hora_limite': horaLimite?.toIso8601String(),
        'grupo_id': grupoId,
        'notas': notas,
        'entrada_anticipada': entradaAnticipada ? 1 : 0,
        'cargo_anticipada': cargoAnticipada,
        'excepcion_anticipada': excepcionAnticipada ? 1 : 0,
        'colchon_adicional': colchonAdicional ? 1 : 0,
      };

  /// Formato `YYYY-MM-DD` para DATE de PostgreSQL.
  static String _formatDateSql(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString())?.toLocal();
  }

  static DateTime? _parseDt(dynamic v) => _parseDate(v);
}

/// Grupo de habitaciones: una empresa o evento que ocupa varias estancias y
/// puede cobrarlas juntas o por separado.
class HostelGrupo {
  const HostelGrupo({
    required this.id,
    required this.nombre,
    this.notas,
    this.activo = true,
    this.color = '#4CAF50',
    this.liderHuespedId,
    this.creadoEn,
    this.updatedAt,
  });

  final int id;
  final String nombre;
  final String? notas;
  final bool activo;

  /// Color del grupo (hex), usado para la franja visual del grid.
  final String color;

  /// Titular que responde por el grupo (empresa/evento).
  final int? liderHuespedId;
  final DateTime? creadoEn;
  final DateTime? updatedAt;

  /// `true` si [huespedId] es el titular líder del grupo.
  bool esLider(int huespedId) => liderHuespedId == huespedId;

  factory HostelGrupo.fromMap(Map<String, dynamic> m) => HostelGrupo(
        id: m['id'] as int,
        nombre: (m['nombre'] as String?) ?? 'Grupo',
        notas: m['notas'] as String?,
        activo: m['activo'] == null
            ? true
            : (m['activo'] is bool
                ? m['activo'] as bool
                : (m['activo'] as num) != 0),
        color: (m['color'] as String?) ?? '#4CAF50',
        liderHuespedId: (m['lider_huesped_id'] as num?)?.toInt(),
        creadoEn: HostelReserva._parseDate(m['creado_en']),
        updatedAt: HostelReserva._parseDate(m['updated_at']),
      );

  Map<String, dynamic> toMap() => {
        if (id > 0) 'id': id,
        'nombre': nombre,
        'notas': notas,
        'activo': activo,
        'color': color,
        'lider_huesped_id': liderHuespedId,
      };
}

/// Una persona (titular o acompañante) vinculada a una estancia.
class HostelPersona {
  const HostelPersona({
    required this.id,
    required this.reservaId,
    required this.huespedId,
    required this.rol,
    this.huesped,
  });

  final int id;
  final int reservaId;
  final int huespedId;

  /// `titular` o `acompanante`.
  final String rol;
  final HostelHuesped? huesped;

  bool get esTitular => rol == 'titular';
  String get etiqueta => esTitular ? 'Titular' : 'Acompañante';

  factory HostelPersona.fromMap(Map<String, dynamic> m) => HostelPersona(
        id: m['id'] as int,
        reservaId: m['reserva_id'] as int,
        huespedId: m['huesped_id'] as int,
        rol: (m['rol'] as String?) ?? 'acompanante',
      );
}

/// Vehículo registrado en una estancia.
class HostelVehiculo {
  const HostelVehiculo({
    required this.id,
    required this.reservaId,
    required this.placa,
    this.modelo,
  });

  final int id;
  final int reservaId;
  final String placa;
  final String? modelo;

  factory HostelVehiculo.fromMap(Map<String, dynamic> m) => HostelVehiculo(
        id: m['id'] as int,
        reservaId: m['reserva_id'] as int,
        placa: m['placa'] as String,
        modelo: m['modelo'] as String?,
      );
}

/// Vehículo pendiente de guardar (entrada del formulario de check-in).
class HostelVehiculoInput {
  const HostelVehiculoInput({required this.placa, this.modelo});

  final String placa;
  final String? modelo;
}

/// Resultado de una fila de la "primera toma del sistema": el estado
/// operativo que se quiere dejar en la habitación, el nombre de referencia
/// del huésped (solo referencia, no se registra en hosteleria_huespedes) y
/// un saldo inicial a favor o deuda.
class AperturaInicialItem {
  const AperturaInicialItem({
    required this.habitacionId,
    required this.numero,
    required this.tipo,
    required this.estadoActual,
    this.estadoOperativo = EstadoHabitacion.libre,
    this.huespedReferencia,
    this.tipoSaldo = TipoSaldoApertura.ninguno,
    this.montoSaldo = 0,
    this.fechaEntrada,
    this.fechaSalida,
  });

  final int habitacionId;
  final String numero;
  final String? tipo;
  final String estadoActual;

  /// 'libre' | 'aseo' | 'mantenimiento' | 'ocupada'
  final String estadoOperativo;

  /// Nombre de referencia del huésped cuando estadoOperativo == 'ocupada'.
  /// Solo referencia: no se crea ni se toca hosteleria_huespedes.
  final String? huespedReferencia;

  /// 'ninguno' | 'favor' | 'deuda'
  final TipoSaldoApertura tipoSaldo;

  final double montoSaldo;

  /// Fecha de entrada (check-in) cuando está ocupada.
  final DateTime? fechaEntrada;

  /// Fecha de salida (check-out) cuando está ocupada.
  final DateTime? fechaSalida;

  AperturaInicialItem copyWith({
    int? habitacionId,
    String? numero,
    String? tipo,
    String? estadoActual,
    String? estadoOperativo,
    String? huespedReferencia,
    TipoSaldoApertura? tipoSaldo,
    double? montoSaldo,
    DateTime? fechaEntrada,
    DateTime? fechaSalida,
  }) {
    return AperturaInicialItem(
      habitacionId: habitacionId ?? this.habitacionId,
      numero: numero ?? this.numero,
      tipo: tipo ?? this.tipo,
      estadoActual: estadoActual ?? this.estadoActual,
      estadoOperativo: estadoOperativo ?? this.estadoOperativo,
      huespedReferencia: huespedReferencia ?? this.huespedReferencia,
      tipoSaldo: tipoSaldo ?? this.tipoSaldo,
      montoSaldo: montoSaldo ?? this.montoSaldo,
      fechaEntrada: fechaEntrada ?? this.fechaEntrada,
      fechaSalida: fechaSalida ?? this.fechaSalida,
    );
  }
}

/// Tipo de saldo inicial para la primera toma del sistema.
enum TipoSaldoApertura {
  ninguno,
  favor,
  deuda;

  String get label => switch (this) {
        TipoSaldoApertura.favor => 'A favor',
        TipoSaldoApertura.deuda => 'Deuda',
        TipoSaldoApertura.ninguno => 'Ninguno',
      };
}
