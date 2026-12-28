import '../../../core/models/hosteleria_models.dart';
import '../../../core/models/habitacion_models.dart';
import '../../../core/models/pos_models.dart';
import 'cuenta_models.dart';
import 'grupo_models.dart';
import 'hostel_cuentas_repository.dart';
import 'hostel_db_backend.dart';
import 'hostel_estancia_calculos.dart';
import 'metodo_pago_models.dart';

/// Repositorio del módulo Hostelería.
///
/// Lee habitaciones de `habitaciones` (las del POS) y gestiona las tablas
/// propias: `hosteleria_huespedes`, `hosteleria_reservas`,
/// `hosteleria_reserva_personas` y `hosteleria_vehiculos`.
///
/// Trabaja sobre un [HostelDbBackend] que puede ser PostgreSQL (producción)
/// o SQLite (pruebas locales sin tocar la BD real).
class HosteleriaRepository {
  HosteleriaRepository(this._db) : cuentas = HostelCuentasRepository(_db);

  final HostelDbBackend _db;

  /// Operaciones de cuentas (deudas y saldos a favor) del mismo backend.
  final HostelCuentasRepository cuentas;

  // -------------------------------------------------------------------
  // Habitaciones (habitaciones — compartidas con el POS)
  // -------------------------------------------------------------------

  static const String _selectHabitacion = '''
    SELECT h.id, h.numero, h.piso, h.tipo, h.tipo_id, h.activo, h.creado_en,
           h.updated_at, h.estado, h.estado_notas,
           COALESCE(t.nombre, h.tipo) AS tipo_display,
           t.capacidad AS capacidad,
            t.costo AS costo
      FROM habitaciones h
      LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id
  ''';

  Future<List<Habitacion>> getHabitaciones({bool soloActivas = false}) async {
    final rows = await _db.executeSql(
      '$_selectHabitacion${soloActivas ? ' WHERE h.activo = 1' : ''} '
      'ORDER BY h.numero',
    );
    return rows.map(Habitacion.fromMap).toList();
  }

  Future<Habitacion?> getHabitacionById(int habitacionId) async {
    final rows = await _db.executeSql(
      '$_selectHabitacion WHERE h.id = \$1 LIMIT 1',
      params: [habitacionId],
    );
    return rows.isEmpty ? null : Habitacion.fromMap(rows.first);
  }

  /// Catálogo de tipos con capacidad y costo configurado.
  Future<List<TipoHabitacion>> getTiposHabitacion() async {
    final rows = await _db.executeSql(
      'SELECT id, nombre, capacidad, COALESCE(costo, 0) AS costo, '
      'COALESCE(costo_horas, 0) AS costo_horas, '
      'COALESCE(costo_anticipada, 0) AS costo_anticipada, '
      'COALESCE(activo, 1) AS activo, creado_en, updated_at '
      'FROM tipos_habitacion ORDER BY nombre',
    );
    return rows.map(TipoHabitacion.fromMap).toList();
  }

  /// Costo vigente de una habitación, para mostrarlo en el paso de pago.
  /// Si se pasa [modalidad], devuelve el costo según la modalidad:
  /// - noche: costo por noche
  /// - horas: costo por bloque OP (tarifa fija de OP configurada en el tipo)
  Future<double> costoPorHabitacion(
    int habitacionId, {
    ModalidadEstancia? modalidad,
    bool entradaAnticipada = false,
  }) async {
    final rows = await _db.executeSql(
      'SELECT COALESCE(t.costo, 0) AS costo, COALESCE(t.costo_horas, 0) AS costo_horas, '
      'COALESCE(t.costo_anticipada, 0) AS costo_anticipada '
      'FROM habitaciones h '
      'LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id '
      'WHERE h.id = \$1 LIMIT 1',
      params: [habitacionId],
    );
    if (rows.isEmpty) return 0;
    if (entradaAnticipada) {
      return (rows.first['costo_anticipada'] as num?)?.toDouble() ?? 0;
    }
    final costoNoche = (rows.first['costo'] as num?)?.toDouble() ?? 0;
    final costoHoras = (rows.first['costo_horas'] as num?)?.toDouble() ?? 0;
    if (modalidad == ModalidadEstancia.horas) {
      return costoHoras;
    }
    return costoNoche;
  }

  /// Tarifa única de entrada anticipada de una habitación.
  Future<double> costoAnticipadoPorHabitacion(int habitacionId) =>
      costoPorHabitacion(habitacionId, entradaAnticipada: true);

  /// Asigna los costos que se cargarán en el check-in de ese tipo.
  /// - [costoNoche]: para modalidad noche (se multiplica por noches)
  /// - [costoHoras]: para modalidad horas/OP (se cobra por bloque de horas)
  /// - [costoAnticipada]: cargo único si se acepta entrada anticipada
  Future<void> actualizarCostosTipo(
    int id,
    double costoNoche,
    double costoHoras, {
    double? costoAnticipada,
  }) async {
    if (costoNoche < 0) {
      throw ArgumentError.value(
          costoNoche, 'costoNoche', 'No puede ser negativo');
    }
    if (costoHoras < 0) {
      throw ArgumentError.value(
          costoHoras, 'costoHoras', 'No puede ser negativo');
    }
    if (costoAnticipada != null && costoAnticipada < 0) {
      throw ArgumentError.value(
          costoAnticipada, 'costoAnticipada', 'No puede ser negativo');
    }
    final cambios = <String, dynamic>{
      'costo': costoNoche,
      'costo_horas': costoHoras,
      if (costoAnticipada != null) 'costo_anticipada': costoAnticipada,
    };
    await _db.updateById('tipos_habitacion', id, cambios);
  }

  /// Compatibilidad: actualiza solo el costo nocturno.
  /// Mantiene costo_horas leyendo el valor actual.
  Future<void> actualizarCostoTipo(int id, double costo) async {
    if (costo < 0) {
      throw ArgumentError.value(costo, 'costo', 'No puede ser negativo');
    }
    await _db.updateById('tipos_habitacion', id, {'costo': costo});
  }

  /// Cambia el estado operativo de la habitación (libre/aseo/mantenimiento).
  Future<void> setEstadoHabitacion(
    int habitacionId,
    String estado, {
    String? notas,
  }) async {
    await _db.updateById('habitaciones', habitacionId, {
      'estado': estado,
      'estado_notas': _limpiar(notas),
      'estado_actualizado_en': DateTime.now().toIso8601String(),
    });
  }

  /// Marca la habitación como limpia y disponible.
  Future<void> marcarLimpia(int habitacionId) =>
      setEstadoHabitacion(habitacionId, EstadoHabitacion.libre);

  /// Envía la habitación a aseo (limpieza pendiente).
  ///
  /// Si la habitación tiene una reserva en estado `ocupada`, primero realiza
  /// el check-out (finaliza la reserva y registra la hora de salida) y luego
  /// deja la habitación en `aseo`. Si no hay reserva ocupada, solo cambia el
  /// estado operativo de la habitación.
  Future<void> enviarAAseo(int habitacionId, {String? notas}) async {
    final reserva = await getReservaActivaDeHabitacion(habitacionId);
    if (reserva != null && reserva.estado == HostelReservaEstado.ocupada) {
      // Check-out automático: finaliza la reserva y deja la habitación en aseo.
      await realizarCheckOut(reserva.id, habitacionId: habitacionId);
    } else {
      await setEstadoHabitacion(habitacionId, EstadoHabitacion.aseo,
          notas: notas);
    }
  }

  /// Pone la habitación en mantenimiento (no vendible).
  Future<void> ponerEnMantenimiento(int habitacionId, {String? notas}) =>
      setEstadoHabitacion(habitacionId, EstadoHabitacion.mantenimiento,
          notas: notas);

  // -------------------------------------------------------------------
  // Huéspedes
  // -------------------------------------------------------------------

  Future<HostelHuesped> saveHuesped({
    int? id,
    required String nombre,
    String? apellido,
    String? tipoDocumento,
    String? numeroDocumento,
    DateTime? fechaNacimiento,
    String? estadoCivil,
    String? nacionalidad,
    String? profesion,
    String? procedencia,
    String? destino,
    String? telefono,
    String? correo,
    String? notas,
  }) async {
    final numDoc = _limpiar(numeroDocumento);
    final esCedula = tipoDocumento == DocumentoTipo.cedula;
    final data = {
      if (id != null && id > 0) 'id': id,
      'nombre': nombre.trim(),
      'apellido': _limpiar(apellido),
      'tipo_documento': _limpiar(tipoDocumento),
      'numero_documento': numDoc,
      'fecha_nacimiento': _fechaSql(fechaNacimiento),
      'estado_civil': _limpiar(estadoCivil),
      'nacionalidad': _limpiar(nacionalidad),
      'profesion': _limpiar(profesion),
      'procedencia': _limpiar(procedencia),
      'destino': _limpiar(destino),
      'telefono': _limpiar(telefono),
      'correo': _limpiar(correo),
      'notas': _limpiar(notas),
      if (esCedula) 'cedula': numDoc,
    };
    if (id != null && id > 0) {
      await _db.updateById('hosteleria_huespedes', id, data);
      return (await getHuespedById(id))!;
    }
    final newId = await _db.insert('hosteleria_huespedes', data);
    return (await getHuespedById(newId))!;
  }

  Future<HostelHuesped?> getHuespedById(int id) async {
    final row = await _db.fetchById('hosteleria_huespedes', id);
    return row == null ? null : HostelHuesped.fromMap(row);
  }

  Future<List<HostelHuesped>> buscarHuespedes({String? q}) async {
    final rows = await _db.fetchAll(
      'hosteleria_huespedes',
      orderBy: 'nombre',
      search: q,
      searchColumn: 'nombre',
    );
    return rows.map(HostelHuesped.fromMap).toList();
  }

  /// Busca un huésped por número de documento (cedula o numero_documento).
  Future<HostelHuesped?> buscarHuespedPorDocumento(String documento) async {
    final doc = documento.trim();
    if (doc.isEmpty) return null;
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_huespedes '
      'WHERE numero_documento = \$1 OR cedula = \$1 '
      'LIMIT 1',
      params: [doc],
    );
    if (rows.isEmpty) return null;
    return HostelHuesped.fromMap(rows.first);
  }

  // -------------------------------------------------------------------
  // Reservas / estancias
  // -------------------------------------------------------------------

  static const String _personasAlojadasSubquery =
      '(SELECT COUNT(*) FROM hosteleria_reserva_personas p '
      'WHERE p.reserva_id = r.id) AS personas_alojadas';

  /// Reservas JOIN huésped + habitación para mostrar nombres en tarjetas.
  Future<List<HostelReserva>> getReservas({String? estado}) async {
    final params = <dynamic>[];
    var where = '';
    if (estado != null) {
      where = ' WHERE r.estado = \$1';
      params.add(estado);
    }
    // Intenta leer el nombre de referencia de hosteleria_apertura_inicial
    // (primera toma del sistema) para mostrarlo como huesped_nombre en el
    // grid. Si la tabla no existe todavía (producción sin DDL), cae a la
    // consulta original que solo usa hosteleria_huespedes.
    try {
      final rows = await _db.executeSql(
        'SELECT r.*, COALESCE(a.huesped_referencia, h.nombre) AS huesped_nombre, '
        'hab.numero AS habitacion_numero, '
        'g.nombre AS grupo_nombre, g.color AS grupo_color, '
        '$_personasAlojadasSubquery '
        'FROM hosteleria_reservas r '
        'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
        'JOIN habitaciones hab ON hab.id = r.habitacion_id '
        'LEFT JOIN hosteleria_grupos g ON g.id = r.grupo_id '
        'LEFT JOIN hosteleria_apertura_inicial a ON a.habitacion_id = r.habitacion_id '
        '$where '
        'ORDER BY r.fecha_inicio DESC',
        params: params,
      );
      return rows.map(HostelReserva.fromMap).toList();
    } catch (_) {
      final rows = await _db.executeSql(
        'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
        'g.nombre AS grupo_nombre, g.color AS grupo_color, '
        '$_personasAlojadasSubquery '
        'FROM hosteleria_reservas r '
        'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
        'JOIN habitaciones hab ON hab.id = r.habitacion_id '
        'LEFT JOIN hosteleria_grupos g ON g.id = r.grupo_id'
        '$where '
        'ORDER BY r.fecha_inicio DESC',
        params: params,
      );
      return rows.map(HostelReserva.fromMap).toList();
    }
  }

  /// Reservas no canceladas que solapan un rango de fechas (vistas semana/mes).
  /// Incluye finalizadas para mostrar el historial de ocupación.
  Future<List<HostelReserva>> getReservasEnRango(
    DateTime desde,
    DateTime hasta,
  ) async {
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      'g.nombre AS grupo_nombre, g.color AS grupo_color, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'LEFT JOIN hosteleria_grupos g ON g.id = r.grupo_id '
      'WHERE r.estado <> \'cancelada\' '
      'AND r.fecha_inicio <= \$1 AND r.fecha_fin >= \$2 '
      'ORDER BY r.fecha_inicio',
      params: [_fechaSql(hasta), _fechaSql(desde)],
    );
    return rows.map(HostelReserva.fromMap).toList();
  }

  /// Reserva activa (no cancelada/finalizada) de una habitación, si existe.
  Future<HostelReserva?> getReservaActivaDeHabitacion(int habitacionId) async {
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'WHERE r.habitacion_id = \$1 '
      'AND r.estado IN (\'reservada\', \'ocupada\') '
      'ORDER BY r.fecha_inicio DESC LIMIT 1',
      params: [habitacionId],
    );
    if (rows.isEmpty) return null;
    return HostelReserva.fromMap(rows.first);
  }

  /// Reservas activas (reservada/ocupada) de una habitación con entrada a
  /// partir del día siguiente a [referencia] (por defecto hoy).
  ///
  /// Sirve para avisar antes de un check-in cuando la habitación ya tiene una
  /// reserva para mañana o fechas posteriores. [excluirReservaId] omite la
  /// estancia que se está gestionando.
  Future<List<HostelReserva>> getReservasFuturasDeHabitacion(
    int habitacionId, {
    DateTime? referencia,
    int? excluirReservaId,
  }) async {
    final hoy = referencia ?? DateTime.now();
    final manana = DateTime(hoy.year, hoy.month, hoy.day + 1);
    final params = <dynamic>[habitacionId, _fechaSql(manana)];
    var excluir = '';
    if (excluirReservaId != null) {
      excluir = 'AND r.id <> \$3 ';
      params.add(excluirReservaId);
    }
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'WHERE r.habitacion_id = \$1 '
      'AND r.estado IN (\'reservada\', \'ocupada\') '
      'AND r.fecha_inicio >= \$2 '
      '$excluir'
      'ORDER BY r.fecha_inicio, r.id',
      params: params,
    );
    return rows.map(HostelReserva.fromMap).toList();
  }

  // -------------------------------------------------------------------
  // Grupos de habitaciones (empresas / eventos)
  // -------------------------------------------------------------------

  /// Grupos activos, ordenados por nombre.
  Future<List<HostelGrupo>> getGrupos({bool soloActivos = true}) async {
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_grupos'
      '${soloActivos ? ' WHERE activo = 1' : ''} '
      'ORDER BY nombre',
    );
    return rows.map(HostelGrupo.fromMap).toList();
  }

  Future<HostelGrupo?> getGrupo(int id) async {
    final row = await _db.fetchById('hosteleria_grupos', id);
    return row == null ? null : HostelGrupo.fromMap(row);
  }

  /// Crea un grupo con un nombre visible (normalmente el nombre de la empresa).
  Future<HostelGrupo> crearGrupo({
    required String nombre,
    String? notas,
    int? liderHuespedId,
    String? color,
  }) async {
    final limpio = nombre.trim();
    if (limpio.isEmpty) {
      throw ArgumentError.value(nombre, 'nombre', 'No puede estar vacío');
    }
    final ahora = DateTime.now().toIso8601String();
    final id = await _db.insert('hosteleria_grupos', {
      'nombre': limpio,
      'notas': _limpiar(notas),
      'activo': 1,
      'lider_huesped_id': liderHuespedId,
      'color': color ?? '#4CAF50',
      'creado_en': ahora,
      'updated_at': ahora,
    });
    return (await getGrupo(id))!;
  }

  Future<void> actualizarGrupo(
    int id, {
    String? nombre,
    String? notas,
    bool? activo,
    String? color,
  }) async {
    final cambios = <String, dynamic>{
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (nombre != null) {
      final limpio = nombre.trim();
      if (limpio.isEmpty) {
        throw ArgumentError.value(nombre, 'nombre', 'No puede estar vacío');
      }
      cambios['nombre'] = limpio;
    }
    if (notas != null) cambios['notas'] = _limpiar(notas);
    if (activo != null) cambios['activo'] = activo ? 1 : 0;
    if (color != null) cambios['color'] = color;
    await _db.updateById('hosteleria_grupos', id, cambios);
  }

  /// Archiva el grupo sin borrar sus estancias: las deja sin grupo para que
  /// sigan visibles y cobrables de forma individual.
  Future<void> archivarGrupo(int id) async {
    await _db.transaction((tx) async {
      await tx.executeCommand(
        'UPDATE hosteleria_reservas SET grupo_id = NULL WHERE grupo_id = \$1',
        params: [id],
      );
      await tx.updateById('hosteleria_grupos', id, {
        'activo': 0,
        'updated_at': DateTime.now().toIso8601String(),
      });
    });
  }

  /// Asocia una reserva a un grupo (o la quita con `grupoId` nulo).
  Future<void> asignarReservaAGrupo({
    required int reservaId,
    int? grupoId,
  }) async {
    if (grupoId != null) {
      final grupo = await getGrupo(grupoId);
      if (grupo == null || !grupo.activo) {
        throw Exception('El grupo destino no existe o está archivado.');
      }
    }
    await _db.updateById('hosteleria_reservas', reservaId, {
      'grupo_id': grupoId,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  /// Cambia el líder del grupo. [huespedId] debe ser el titular de una de sus
  /// estancias; `null` deja el grupo sin líder asignado.
  Future<void> asignarLiderGrupo({
    required int grupoId,
    required int? huespedId,
  }) async {
    if (huespedId != null) {
      final reservas = await getReservasDeGrupo(grupoId);
      if (!reservas.any((r) => r.huespedId == huespedId)) {
        throw Exception(
          'El líder debe ser el titular de una habitación del grupo.',
        );
      }
    }
    await _db.updateById('hosteleria_grupos', grupoId, {
      'lider_huesped_id': huespedId,
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  /// Estancias activas (reservadas u ocupadas) que pertenecen a un grupo.
  Future<List<HostelReserva>> getReservasDeGrupo(int grupoId) async {
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      "WHERE r.grupo_id = \$1 AND r.estado IN ('reservada', 'ocupada') "
      'ORDER BY hab.numero',
      params: [grupoId],
    );
    return rows.map(HostelReserva.fromMap).toList();
  }

  /// Deuda pendiente por reserva, limitada a los grupos activos.
  Future<Map<int, double>> _deudaPorReservaDeGrupos() async {
    final rows = await _db.executeSql(
      'SELECT r.id AS reserva_id, '
      'COALESCE(SUM(CASE WHEN c.tipo = \'deuda\' AND c.estado = \'pendiente\' '
      'THEN COALESCE(c.monto_pendiente, c.monto) ELSE 0 END), 0) AS total '
      'FROM hosteleria_reservas r '
      'LEFT JOIN hosteleria_cuentas c ON c.reserva_id = r.id '
      'WHERE r.grupo_id IS NOT NULL '
      "AND r.estado IN ('reservada', 'ocupada') "
      'GROUP BY r.id',
    );
    return {
      for (final r in rows)
        r['reserva_id'] as int: ((r['total'] as num?)?.toDouble() ?? 0),
    };
  }

  /// Grupos con sus habitaciones y el total pendiente.
  Future<List<GrupoResumen>> getGruposResumen() async {
    final grupos = await getGrupos();
    if (grupos.isEmpty) return const [];
    final reservas = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      '$_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'WHERE r.grupo_id IS NOT NULL '
      "AND r.estado IN ('reservada', 'ocupada') "
      'ORDER BY hab.numero',
    );
    final deudas = await _deudaPorReservaDeGrupos();
    final porGrupo = <int, List<GrupoEstancia>>{};
    for (final fila in reservas) {
      final reserva = HostelReserva.fromMap(fila);
      final grupoId = reserva.grupoId;
      if (grupoId == null) continue;
      (porGrupo[grupoId] ??= <GrupoEstancia>[]).add(
        GrupoEstancia(
          reserva: reserva,
          deuda: deudas[reserva.id] ?? 0,
        ),
      );
    }
    return [
      for (final grupo in grupos)
        GrupoResumen(
          grupo: grupo,
          estancias: porGrupo[grupo.id] ?? const [],
        ),
    ];
  }

  Future<GrupoResumen?> getGrupoResumen(int grupoId) async {
    final grupo = await getGrupo(grupoId);
    if (grupo == null) return null;
    final reservas = await getReservasDeGrupo(grupoId);
    final deudas = await _deudaPorReservaDeGrupos();
    return GrupoResumen(
      grupo: grupo,
      estancias: [
        for (final r in reservas)
          GrupoEstancia(reserva: r, deuda: deudas[r.id] ?? 0),
      ],
    );
  }

  /// Tarifa anticipada vigente dentro de la transacción que crea/actualiza
  /// la estancia, para guardar el cargo exacto en la reserva y en la cuenta.
  Future<double> _costoAnticipadaEnTx(
    HostelDbBackend tx,
    int habitacionId,
  ) async {
    final filas = await tx.executeSql(
      'SELECT COALESCE(t.costo_anticipada, 0) AS costo_anticipada '
      'FROM habitaciones h '
      'LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id '
      'WHERE h.id = \$1 LIMIT 1',
      params: [habitacionId],
    );
    if (filas.isEmpty) return 0;
    return (filas.first['costo_anticipada'] as num?)?.toDouble() ?? 0;
  }

  /// Crea una estancia con titular + acompañantes + vehículos.
  ///
  /// Si [ocupar] es `true` (check-in directo) la reserva nace en estado
  /// `ocupada` con [horaEntrada] = ahora; si no, queda `reservada`.
  /// [capacidadMax] limita el total de personas (titular + acompañantes).
  Future<HostelReserva> crearEstancia({
    required int habitacionId,
    required DateTime fechaIngreso,
    required DateTime fechaSalida,
    required HostelHuesped titular,
    List<HostelHuesped> acompanantes = const [],
    List<HostelVehiculoInput> vehiculos = const [],
    required int capacidadMax,
    bool ocupar = false,
    ModalidadEstancia modalidad = ModalidadEstancia.noche,
    int? bloqueHoras,
    int noches = 1,
    String? notas,
    PagoCheckin? pago,
    int? grupoId,
    bool? entradaAnticipada,
    bool excepcionAnticipada = false,
    bool colchonAdicional = false,
  }) async {
    _validarCapacidad(1 + acompanantes.length, capacidadMax);
    final ahora = DateTime.now();
    final esHoras = modalidad == ModalidadEstancia.horas;
    final horas = (bloqueHoras == null || bloqueHoras < 1) ? 3 : bloqueHoras;
    final calculo = calcularSalidaEstancia(fechaIngreso);
    // Una reserva futura no tiene hora real de llegada: solo se ancla la
    // salida a las 12:00. La anticipada se decide al hacer el check-in.
    final anticipada = ocupar &&
        !esHoras &&
        calculo.permiteAnticipada &&
        (entradaAnticipada ?? true);
    final salidaEfectiva = !ocupar
        ? anclarSalidaMediodia(fechaSalida)
        : esHoras
            ? fechaIngreso
            : salidaParaEstancia(
                entrada: fechaIngreso,
                fechaSalidaSolicitada: fechaSalida,
                aceptaAnticipada: entradaAnticipada,
              );
    final nochesEfectivas =
        ocupar && !esHoras ? nochesEntre(fechaIngreso, salidaEfectiva) : noches;
    final newId = await _db.transaction((tx) async {
      final cargoAnticipada = anticipada && !excepcionAnticipada
          ? await _costoAnticipadaEnTx(tx, habitacionId)
          : 0.0;
      final reservaId = await tx.insert('hosteleria_reservas', {
        'habitacion_id': habitacionId,
        'huesped_id': titular.id,
        'fecha_inicio': _fechaSql(fechaIngreso),
        'fecha_fin': _fechaSql(salidaEfectiva),
        'estado': ocupar ? 'ocupada' : 'reservada',
        'hora_entrada': ocupar ? fechaIngreso.toIso8601String() : null,
        'modalidad': modalidad.toDb(),
        'bloque_horas': esHoras ? horas : null,
        'hora_limite': (ocupar && esHoras)
            ? fechaIngreso.add(Duration(hours: horas)).toIso8601String()
            : null,
        'grupo_id': grupoId,
        'entrada_anticipada': anticipada ? 1 : 0,
        'cargo_anticipada': cargoAnticipada,
        'excepcion_anticipada': anticipada && excepcionAnticipada ? 1 : 0,
        'colchon_adicional': colchonAdicional ? 1 : 0,
        'notas': _limpiar(notas),
        // En el check-in directo la estancia nace con la misma marca de
        // tiempo que su hora de entrada (sin reserva previa).
        'creado_en': (ocupar ? fechaIngreso : ahora).toIso8601String(),
      });
      await _insertPersonas(tx, reservaId, titular, acompanantes);
      await _insertVehiculos(tx, reservaId, vehiculos);
      if (grupoId != null) {
        // El primer huésped del grupo queda como líder si aún no hay uno.
        await tx.executeCommand(
          'UPDATE hosteleria_grupos SET lider_huesped_id = \$1, '
          'updated_at = \$2 WHERE id = \$3 AND lider_huesped_id IS NULL',
          params: [titular.id, ahora.toIso8601String(), grupoId],
        );
      }
      if (ocupar) {
        // Deuda del tipo + pago opcional del paso 2, en la misma transacción.
        // Sin pago queda como "Pendiente por cancelar" y pinta la tarjeta.
        await cuentas.registrarCobroCheckIn(
          tx: tx,
          reservaId: reservaId,
          huespedId: titular.id,
          habitacionId: habitacionId,
          modalidad: modalidad,
          bloqueHoras: esHoras ? horas : null,
          noches: nochesEfectivas,
          cargoAnticipada: cargoAnticipada,
          cargoColchon: colchonAdicional ? costoColchonAdicional : 0.0,
          pago: pago,
        );
      } else if (pago != null && pago.tienePago) {
        // "Dejar reserva paga": solo cuando hay pago anticipado se crea el
        // cargo de habitación de la reserva y se aplica el cobro. Las reservas
        // sin anticipo no generan deuda hasta el ingreso.
        await _registrarAbonoReservaEnTx(
          tx,
          reservaId: reservaId,
          huespedId: titular.id,
          habitacionId: habitacionId,
          modalidad: modalidad,
          bloqueHoras: esHoras ? horas : null,
          noches: noches < 1 ? 1 : noches,
          colchonAdicional: colchonAdicional,
          pago: pago,
          ahoraIso: ahora.toIso8601String(),
        );
      }
      return reservaId;
    });
    return (await _getReservaById(newId))!;
  }

  /// Registra un abono o el pago completo de una reserva antes del check-in
  /// ("dejar reserva paga" desde el detalle de la reserva).
  ///
  /// Crea el cargo `'Habitación ...'` de la reserva si todavía no existía (por
  /// ejemplo si se reservó sin pagar), aplica el pago (efectivo, Bs, líneas o
  /// saldo a favor) solo a ese cargo y deja el exceso como saldo a favor. Todo
  /// dentro de una transacción y marcado con `notaOrigenAnticipoReserva` para
  /// que el ingreso cobre únicamente la diferencia y la anulación de check-in
  /// conserve este dinero.
  Future<void> registrarAbonoReserva(
    int reservaId, {
    required PagoCheckin pago,
  }) async {
    if (!pago.tienePago) {
      throw ArgumentError.value(
          pago.montoTotal, 'montoRecibido', 'Debe ser mayor que 0');
    }
    await _db.transaction((tx) async {
      final filas = await tx.executeSql(
        'SELECT huesped_id, habitacion_id, modalidad, bloque_horas, '
        'fecha_inicio, fecha_fin, colchon_adicional, estado '
        'FROM hosteleria_reservas WHERE id = \$1 LIMIT 1',
        params: [reservaId],
      );
      if (filas.isEmpty) {
        throw Exception('No existe la reserva $reservaId');
      }
      final r = filas.first;
      if (r['estado'] != HostelReservaEstado.reservada.toDb()) {
        throw Exception(
            'Solo se puede abonar por adelantado a una reserva vigente.');
      }
      final modalidad = ModalidadEstancia.fromDb(r['modalidad'] as String?);
      final esHoras = modalidad == ModalidadEstancia.horas;
      final ingreso = DateTime.parse(r['fecha_inicio'] as String);
      final salida = DateTime.parse(r['fecha_fin'] as String);
      final noches = esHoras ? 1 : nochesEntre(ingreso, salida);
      final colchon = ((r['colchon_adicional'] as num?) ?? 0).toInt() == 1;
      await _registrarAbonoReservaEnTx(
        tx,
        reservaId: reservaId,
        huespedId: r['huesped_id'] as int,
        habitacionId: r['habitacion_id'] as int,
        modalidad: modalidad,
        bloqueHoras: r['bloque_horas'] as int?,
        noches: noches,
        colchonAdicional: colchon,
        pago: pago,
        ahoraIso: DateTime.now().toIso8601String(),
      );
    });
  }

  Future<void> _registrarAbonoReservaEnTx(
    HostelDbBackend tx, {
    required int reservaId,
    required int huespedId,
    required int habitacionId,
    required ModalidadEstancia modalidad,
    required int? bloqueHoras,
    required int noches,
    required bool colchonAdicional,
    required PagoCheckin pago,
    required String ahoraIso,
  }) async {
    final infoHab = await tx.executeSql(
      'SELECT h.numero, COALESCE(t.costo, 0) AS costo, '
      'COALESCE(t.costo_horas, 0) AS costo_horas '
      'FROM habitaciones h '
      'LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id '
      'WHERE h.id = \$1 LIMIT 1',
      params: [habitacionId],
    );
    final costoNoche = infoHab.isEmpty
        ? 0.0
        : (infoHab.first['costo'] as num?)?.toDouble() ?? 0.0;
    final costoHoras = infoHab.isEmpty
        ? 0.0
        : (infoHab.first['costo_horas'] as num?)?.toDouble() ?? 0.0;
    final numero = infoHab.isEmpty ? '' : (infoHab.first['numero'] ?? '');
    final esHoras = modalidad == ModalidadEstancia.horas;
    final nochesCobradas = noches < 1 ? 1 : noches;
    final baseHab = esHoras ? costoHoras : costoNoche * nochesCobradas;
    final costoCargo =
        baseHab + (colchonAdicional ? costoColchonAdicional : 0.0);
    final detalle = esHoras
        ? 'OP ${bloqueHoras ?? 3} h'
        : nochesCobradas > 1
            ? '$nochesCobradas noches'
            : 'Noche';

    final existentes = await tx.executeSql(
      'SELECT id, monto_pendiente, pagado_en FROM hosteleria_cuentas '
      "WHERE reserva_id = \$1 AND tipo = 'deuda' "
      "AND descripcion LIKE 'Habitación %' ORDER BY id LIMIT 1",
      params: [reservaId],
    );
    int? idCargo;
    if (existentes.isNotEmpty) {
      final id = existentes.first['id'] as int;
      idCargo = id;
      final ap = await tx.executeSql(
        'SELECT COALESCE(SUM(monto), 0) AS aplicado '
        'FROM hosteleria_pago_aplicaciones WHERE cuenta_id = \$1',
        params: [id],
      );
      final aplicado = (ap.first['aplicado'] as num?)?.toDouble() ?? 0.0;
      var restante = costoCargo - aplicado;
      if (restante < 0) restante = 0.0;
      final pagada = restante <= 0.005;
      await tx.updateById('hosteleria_cuentas', id, {
        'descripcion': 'Habitación $numero · $detalle',
        'monto': restante,
        'monto_original': costoCargo,
        'monto_pendiente': restante,
        'estado': pagada ? CuentaEstado.pagada : CuentaEstado.pendiente,
        'pagado_en':
            pagada ? (existentes.first['pagado_en'] ?? ahoraIso) : null,
      });
    } else if (costoCargo > 0.005) {
      idCargo = await tx.insert('hosteleria_cuentas', {
        'huesped_id': huespedId,
        'reserva_id': reservaId,
        'tipo': CuentaTipo.deuda,
        'descripcion': 'Habitación $numero · $detalle',
        'monto': costoCargo,
        'monto_original': costoCargo,
        'monto_pendiente': costoCargo,
        'estado': CuentaEstado.pendiente,
        'creado_en': ahoraIso,
      });
    }

    await cuentas.registrarPago(
      pago: PagoCheckin(
        metodo: pago.metodo,
        montoRecibido: pago.montoRecibido,
        usarSaldoFavor: pago.usarSaldoFavor,
        lineas: pago.lineas,
        sesionId: pago.sesionId,
        usuarioId: pago.usuarioId,
        notaOrigen: notaOrigenAnticipoReserva,
      ),
      // Nunca se aplican anticipos a deudas ajenas de otras estancias.
      cuentaIds: idCargo != null ? [idCargo] : const [-1],
      huespedId: huespedId,
      reservaId: reservaId,
      txExistente: tx,
    );
  }

  /// Completa el check-in de una reserva existente: actualiza el titular,
  /// agrega acompañantes/vehículos y pasa la reserva a `ocupada` con la hora
  /// de entrada actual.
  Future<HostelReserva> realizarCheckInCompleto({
    required int reservaId,
    required HostelHuesped titular,
    List<HostelHuesped> acompanantes = const [],
    List<HostelVehiculoInput> vehiculos = const [],
    required int capacidadMax,
    ModalidadEstancia modalidad = ModalidadEstancia.noche,
    int? bloqueHoras,
    int noches = 1,
    String? notas,
    PagoCheckin? pago,
    int? grupoId,
    DateTime? fechaIngreso,
    DateTime? fechaSalida,
    bool? entradaAnticipada,
    bool excepcionAnticipada = false,
    bool colchonAdicional = false,
  }) async {
    _validarCapacidad(1 + acompanantes.length, capacidadMax);
    final reservaActual = await _getReservaById(reservaId);
    if (reservaActual == null) {
      throw Exception('No existe la reserva $reservaId');
    }
    final ahora = DateTime.now();
    final ingresoEfectivo = fechaIngreso ?? ahora;
    final esHoras = modalidad == ModalidadEstancia.horas;
    final horas = (bloqueHoras == null || bloqueHoras < 1) ? 3 : bloqueHoras;
    final calculo = calcularSalidaEstancia(ingresoEfectivo);
    final anticipada =
        !esHoras && calculo.permiteAnticipada && (entradaAnticipada ?? true);
    final salidaEfectiva = esHoras
        ? ingresoEfectivo
        : salidaParaEstancia(
            entrada: ingresoEfectivo,
            fechaSalidaSolicitada: fechaSalida ?? reservaActual.fechaSalida,
            aceptaAnticipada: entradaAnticipada,
          );
    final nochesEfectivas =
        esHoras ? noches : nochesEntre(ingresoEfectivo, salidaEfectiva);
    await _db.transaction((tx) async {
      final cargoAnticipada = anticipada && !excepcionAnticipada
          ? await _costoAnticipadaEnTx(tx, reservaActual.habitacionId)
          : 0.0;
      await tx.updateById('hosteleria_reservas', reservaId, {
        'huesped_id': titular.id,
        'estado': 'ocupada',
        'fecha_inicio': _fechaSql(ingresoEfectivo),
        'fecha_fin': _fechaSql(salidaEfectiva),
        'hora_entrada': ingresoEfectivo.toIso8601String(),
        'modalidad': modalidad.toDb(),
        'bloque_horas': esHoras ? horas : null,
        'hora_limite': esHoras
            ? ingresoEfectivo.add(Duration(hours: horas)).toIso8601String()
            : null,
        // El diálogo precarga el grupo actual, por lo que enviar null lo quita.
        'grupo_id': grupoId,
        'entrada_anticipada': anticipada ? 1 : 0,
        'cargo_anticipada': cargoAnticipada,
        'excepcion_anticipada': anticipada && excepcionAnticipada ? 1 : 0,
        'colchon_adicional': colchonAdicional ? 1 : 0,
        // Solo se escribe si el check-in trajo una observación; si no, se
        // conserva la que ya tenía la reserva (o queda null).
        if (notas != null) 'notas': _limpiar(notas),
      });
      await tx.executeCommand(
        'DELETE FROM hosteleria_reserva_personas WHERE reserva_id = \$1',
        params: [reservaId],
      );
      await tx.executeCommand(
        'DELETE FROM hosteleria_vehiculos WHERE reserva_id = \$1',
        params: [reservaId],
      );
      await _insertPersonas(tx, reservaId, titular, acompanantes);
      await _insertVehiculos(tx, reservaId, vehiculos);
      if (grupoId != null) {
        // El primer huésped del grupo queda como líder si aún no hay uno.
        await tx.executeCommand(
          'UPDATE hosteleria_grupos SET lider_huesped_id = \$1, '
          'updated_at = \$2 WHERE id = \$3 AND lider_huesped_id IS NULL',
          params: [titular.id, ahora.toIso8601String(), grupoId],
        );
      }
      await cuentas.registrarCobroCheckIn(
        tx: tx,
        reservaId: reservaId,
        huespedId: titular.id,
        habitacionId: reservaActual.habitacionId,
        modalidad: modalidad,
        bloqueHoras: esHoras ? horas : null,
        noches: nochesEfectivas,
        cargoAnticipada: cargoAnticipada,
        cargoColchon: colchonAdicional ? costoColchonAdicional : 0.0,
        pago: pago,
      );
    });
    return (await _getReservaById(reservaId))!;
  }

  Future<void> actualizarEstado(
      int reservaId, HostelReservaEstado estado) async {
    await _db.updateById('hosteleria_reservas', reservaId, {
      'estado': estado.toDb(),
    });
  }

  /// Guarda/actualiza la observación de una estancia durante la ocupación.
  ///
  /// En el check-in la observación se registra en el huésped; este método
  /// permite agregarla después desde el modal de habitación ocupada sin
  /// cerrar la estancia ni tocar los datos del cliente.
  Future<void> actualizarNotasReserva(int reservaId, String? notas) async {
    await _db.updateById('hosteleria_reservas', reservaId, {
      'notas': _limpiar(notas),
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  /// Cancela una reserva aún no ocupada.
  ///
  /// Si tenía pagos/anticipos, el dinero recibido y los saldos a favor se
  /// conservan en el libro del cliente; únicamente se cierra el saldo
  /// pendiente no cobrado de los cargos de habitación/entrada anticipada de
  /// esa reserva para que no quede una deuda abierta de una reserva anulada.
  Future<void> cancelarReserva(int reservaId) => _db.transaction((tx) async {
        final ahora = DateTime.now().toIso8601String();
        await tx.updateById('hosteleria_reservas', reservaId, {
          'estado': HostelReservaEstado.cancelada.toDb(),
          'updated_at': ahora,
        });
        await tx.executeCommand(
          "UPDATE hosteleria_cuentas SET monto = 0, monto_pendiente = 0, "
          "estado = 'pagada', pagado_en = \$1, referencia = \$2 "
          "WHERE reserva_id = \$3 AND tipo = 'deuda' AND estado = 'pendiente' "
          "AND (descripcion LIKE 'Habitación %' "
          "OR descripcion LIKE 'Entrada anticipada %')",
          params: [ahora, 'RESERVA-CANCELADA-$reservaId', reservaId],
        );
      });

  /// Crea una cuenta (deuda o a favor) asociada directamente a un grupo,
  /// sin relacionarse con una reserva específica.
  /// El [huespedId] suele ser el líder del grupo o el operador que la crea.
  Future<void> crearCuentaGrupo({
    required int grupoId,
    required int huespedId,
    required CuentaTipo tipo,
    required double monto,
    required String descripcion,
  }) async {
    final ahora = DateTime.now().toIso8601String();
    await _db.transaction((tx) async {
      await tx.insert('hosteleria_cuentas', {
        'huesped_id': huespedId,
        'reserva_id': null,
        'grupo_id': grupoId,
        'tipo': tipo == CuentaTipo.deuda ? 'deuda' : 'favor',
        'descripcion': descripcion,
        'monto': monto,
        'monto_original': monto,
        'monto_pendiente': tipo == CuentaTipo.favor ? monto : monto,
        'estado': tipo == CuentaTipo.favor ? CuentaEstado.pendiente : CuentaEstado.pendiente,
        'creado_en': ahora,
      });
    });
  }

  /// Obtiene el resumen de cuentas (deuda y a favor) de un grupo.
  Future<Map<String, dynamic>> getResumenCuentaGrupo(int grupoId) async {
    final deudas = await _db.executeSql(
      'SELECT COALESCE(SUM(monto_pendiente), 0) AS total_deuda, '
      'COALESCE(SUM(CASE WHEN estado = ''pendiente'', monto_pendiente, 0)) AS deuda_pendiente '
      'FROM hosteleria_cuentas WHERE grupo_id = \$1 AND tipo = ''deuda''',
      params: [grupoId],
    );
    final favor = await _db.executeSql(
      'SELECT COALESCE(SUM(monto_pendiente), 0) AS total_favor, '
      'COALESCE(SUM(CASE WHEN estado = ''pendiente'', monto_pendiente, 0)) AS favor_pendiente '
      'FROM hosteleria_cuentas WHERE grupo_id = \$1 AND tipo = ''favor''',
      params: [grupoId],
    );
    return {
      'total_deuda': deudas.first['total_deuda'] as num,
      'deuda_pendiente': deudas.first['deuda_pendiente'] as num,
      'total_favor': favor.first['total_favor'] as num,
      'favor_pendiente': favor.first['favor_pendiente'] as num,
    };
  }

  /// Lista todas las cuentas (deuda y a favor) de un grupo, para su visualización.
  Future<List<Map<String, dynamic>>> listarCuentasGrupo(int grupoId) async {
    final filas = await _db.executeSql(
      'SELECT id, huesped_id, descripcion, monto, monto_pendiente, '
      'tipo, estado, creado_en '
      'FROM hosteleria_cuentas WHERE grupo_id = \$1 ORDER BY creado_en DESC',
      params: [grupoId],
    );
    return filas;
  }

  /// Cambia una reserva/estancia a otra habitación.
  ///
  /// Valida que el destino exista, esté activo y que no tenga otra reserva
  /// activa que se solape con las mismas fechas.
  Future<void> moverReserva({
    required int reservaId,
    required int nuevaHabitacionId,
  }) async {
    await _db.transaction((tx) async {
      final reservas = await tx.executeSql(
        'SELECT habitacion_id, fecha_inicio, fecha_fin, estado '
        'FROM hosteleria_reservas WHERE id = \$1 LIMIT 1',
        params: [reservaId],
      );
      if (reservas.isEmpty) {
        throw Exception('No existe la reserva.');
      }
      final reserva = reservas.first;
      if (reserva['habitacion_id'] == nuevaHabitacionId) return;
      final estado = reserva['estado'] as String? ?? '';
      if (estado == 'cancelada' || estado == 'finalizada') {
        throw Exception('La estancia ya está cerrada.');
      }

      final habitaciones = await tx.executeSql(
        'SELECT activo FROM habitaciones WHERE id = \$1 LIMIT 1',
        params: [nuevaHabitacionId],
      );
      if (habitaciones.isEmpty) {
        throw Exception('La habitación destino no existe.');
      }
      if ((habitaciones.first['activo'] as int?) == 0) {
        throw Exception('La habitación destino está inactiva.');
      }

      final inicio = reserva['fecha_inicio'] as String?;
      final fin = reserva['fecha_fin'] as String?;
      if (inicio != null && fin != null) {
        final choques = await tx.executeSql(
          "SELECT id FROM hosteleria_reservas "
          "WHERE habitacion_id = \$1 AND id <> \$2 "
          "AND estado IN ('reservada', 'ocupada') "
          "AND NOT (fecha_fin < \$3 OR fecha_inicio > \$4) "
          'LIMIT 1',
          params: [nuevaHabitacionId, reservaId, inicio, fin],
        );
        if (choques.isNotEmpty) {
          throw Exception(
              'La habitación destino ya está reservada en esas fechas.');
        }
      }

      await tx.updateById('hosteleria_reservas', reservaId, {
        'habitacion_id': nuevaHabitacionId,
        'updated_at': DateTime.now().toIso8601String(),
      });
    });
  }

  /// Check-in simple (sin formulario completo). Aplica la misma regla de
  /// salida a las 12:00 y la entrada anticipada por defecto cuando corresponde.
  Future<void> realizarCheckIn(int reservaId, {PagoCheckin? pago}) async {
    final reserva = await _getReservaById(reservaId);
    if (reserva == null) throw Exception('No existe la reserva $reservaId');
    final ahora = DateTime.now();
    final esHoras = reserva.modalidad == ModalidadEstancia.horas;
    final calculo = calcularSalidaEstancia(ahora);
    final anticipada = !esHoras && calculo.permiteAnticipada;
    final salidaEfectiva = esHoras
        ? ahora
        : salidaParaEstancia(
            entrada: ahora,
            fechaSalidaSolicitada: reserva.fechaSalida,
          );
    final nochesEfectivas = esHoras ? 1 : nochesEntre(ahora, salidaEfectiva);
    await _db.transaction((tx) async {
      final cargoAnticipada = anticipada
          ? await _costoAnticipadaEnTx(tx, reserva.habitacionId)
          : 0.0;
      await tx.updateById('hosteleria_reservas', reservaId, {
        'estado': 'ocupada',
        'fecha_fin': _fechaSql(salidaEfectiva),
        'hora_entrada': ahora.toIso8601String(),
        'entrada_anticipada': anticipada ? 1 : 0,
        'cargo_anticipada': cargoAnticipada,
        'excepcion_anticipada': 0,
      });
      await cuentas.registrarCobroCheckIn(
        tx: tx,
        reservaId: reservaId,
        huespedId: reserva.huespedId,
        habitacionId: reserva.habitacionId,
        modalidad: reserva.modalidad,
        bloqueHoras: reserva.bloqueHoras,
        noches: nochesEfectivas,
        cargoAnticipada: cargoAnticipada,
        cargoColchon: reserva.colchonAdicional ? costoColchonAdicional : 0.0,
        pago: pago,
      );
    });
  }

  /// Renueva/extiende una estancia ocupada por noches.
  /// Suma noches a `fecha_fin`, genera el cargo correspondiente y opcionalmente
  /// lo cobra al momento. Retorna la reserva, el id del cargo creado y la
  /// salida anterior para permitir reversión si el cobro no se concreta.
  Future<({HostelReserva reserva, int? cuentaId, DateTime fechaSalidaAnterior})>
      renovarEstancia({
    required int reservaId,
    required int noches,
    PagoCheckin? pago,
  }) async {
    if (noches < 1) {
      throw ArgumentError.value(noches, 'noches', 'Debe ser al menos 1');
    }
    final reserva = await _getReservaById(reservaId);
    if (reserva == null) throw Exception('No existe la reserva $reservaId');
    if (reserva.modalidad != ModalidadEstancia.noche) {
      throw Exception('Solo se puede renovar estancias por noche');
    }

    final ahora = DateTime.now();
    final fechaSalidaAnterior = anclarSalidaMediodia(reserva.fechaSalida);
    final nuevaSalida = salidaRenovada(fechaSalidaAnterior, noches);
    int? cuentaId;

    await _db.transaction((tx) async {
      await tx.updateById('hosteleria_reservas', reservaId, {
        'fecha_fin': _fechaSql(nuevaSalida),
        'updated_at': ahora.toIso8601String(),
      });

      final filas = await tx.executeSql(
        'SELECT h.numero, COALESCE(t.costo, 0) AS costo FROM habitaciones h '
        'LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id '
        'WHERE h.id = \$1 LIMIT 1',
        params: [reserva.habitacionId],
      );
      final costoUnitario = filas.isEmpty
          ? 0.0
          : (filas.first['costo'] as num?)?.toDouble() ?? 0.0;
      final numero = filas.isEmpty ? '' : filas.first['numero'];
      final costo = costoUnitario * noches;
      final detalleNoches = noches > 1 ? '$noches noches' : '1 noche';
      final descripcion =
          'Renovación Habitación $numero · $detalleNoches · ${_fechaSql(ahora)}';
      final descPago = '$descripcion · Pendiente por cancelar';

      if (costo > 0) {
        cuentaId = await tx.insert('hosteleria_cuentas', {
          'huesped_id': reserva.huespedId,
          'reserva_id': reservaId,
          'tipo': CuentaTipo.deuda,
          'descripcion': pago == null ? descPago : descripcion,
          'monto': costo,
          'monto_original': costo,
          'monto_pendiente': costo,
          'estado': CuentaEstado.pendiente,
          'creado_en': ahora.toIso8601String(),
        });
      }

      final cobro = pago;
      final idCuenta = cuentaId;
      if (idCuenta != null &&
          cobro != null &&
          (cobro.montoRecibido > 0 || cobro.usarSaldoFavor)) {
        await cuentas.registrarPago(
          txExistente: tx,
          pago: cobro,
          cuentaIds: [idCuenta],
          huespedId: reserva.huespedId,
          reservaId: reservaId,
        );
      }
    });

    return (
      reserva: (await _getReservaById(reservaId))!,
      cuentaId: cuentaId,
      fechaSalidaAnterior: fechaSalidaAnterior,
    );
  }

  /// Revierte una renovación cuando el cobro no se concretó. Solo elimina el
  /// cargo si sigue pendiente y sin aplicaciones de pago.
  Future<void> revertirRenovacion({
    required int reservaId,
    required DateTime fechaSalidaAnterior,
    int? cuentaId,
  }) async {
    await _db.transaction((tx) async {
      await tx.updateById('hosteleria_reservas', reservaId, {
        'fecha_fin': _fechaSql(fechaSalidaAnterior),
        'updated_at': DateTime.now().toIso8601String(),
      });
      if (cuentaId == null) return;
      final filas = await tx.executeSql(
        "SELECT id, estado, monto_pendiente FROM hosteleria_cuentas "
        "WHERE id = \$1 AND tipo = 'deuda' LIMIT 1",
        params: [cuentaId],
      );
      if (filas.isEmpty) return;
      final f = filas.first;
      final estado = f['estado'] as String? ?? '';
      final pendiente = (f['monto_pendiente'] as num?)?.toDouble() ?? 0;
      final apps = await tx.executeSql(
        'SELECT id FROM hosteleria_pago_aplicaciones WHERE cuenta_id = \$1 LIMIT 1',
        params: [cuentaId],
      );
      if (estado == CuentaEstado.pendiente &&
          pendiente > 0.005 &&
          apps.isEmpty) {
        await tx.deleteById('hosteleria_cuentas', cuentaId);
      }
    });
  }

  /// Check-out: finaliza la reserva y deja la habitación en `aseo`.
  Future<void> realizarCheckOut(int reservaId, {int? habitacionId}) async {
    var habId = habitacionId;
    habId ??= (await _getReservaById(reservaId))?.habitacionId;
    final ahora = DateTime.now();
    await _db.transaction((tx) async {
      await tx.updateById('hosteleria_reservas', reservaId, {
        'estado': 'finalizada',
        'hora_salida': ahora.toIso8601String(),
      });
      if (habId != null) {
        await tx.updateById('habitaciones', habId, {
          'estado': EstadoHabitacion.aseo,
          'estado_notas': null,
          'estado_actualizado_en': ahora.toIso8601String(),
        });
      }
    });
  }

  /// Anula un check-in ya realizado: devuelve la reserva a `reservada` (o
  /// `cancelada` si [cancelarReserva] es true o si fue un check-in directo sin
  /// reserva previa) y revierte el cargo de la habitación junto con los pagos
  /// que lo cubrieron.
  ///
  /// Solo aplica a estancias en estado `ocupada`. Si algún pago vinculado al
  /// cargo del check-in generó un saldo a favor que ya fue utilizado por otro
  /// cobro, la anulación se rechaza para no alterar operaciones ajenas.
  Future<void> anularCheckIn(
    int reservaId, {
    bool cancelarReserva = false,
  }) async {
    await _db.transaction((tx) async {
      final reservas = await tx.executeSql(
        'SELECT id, estado, creado_en, hora_entrada '
        'FROM hosteleria_reservas WHERE id = \$1 LIMIT 1',
        params: [reservaId],
      );
      if (reservas.isEmpty) {
        throw Exception('No existe la reserva $reservaId');
      }
      final reserva = reservas.first;
      if (reserva['estado'] != 'ocupada') {
        throw Exception(
            'Solo se puede anular el check-in de una estancia en curso.');
      }
      final creadoEn = _aFecha(reserva['creado_en']);
      final horaEntrada = _aFecha(reserva['hora_entrada']);
      final checkinDirecto = creadoEn != null &&
          horaEntrada != null &&
          creadoEn.isAtSameMomentAs(horaEntrada);

      // Cargos creados por el check-in (habitación y entrada anticipada).
      final cargos = await tx.executeSql(
        "SELECT id FROM hosteleria_cuentas "
        "WHERE reserva_id = \$1 AND tipo = 'deuda' "
        "AND (descripcion LIKE 'Habitación %' "
        "OR descripcion LIKE 'Entrada anticipada %')",
        params: [reservaId],
      );
      final cargoIds = [for (final c in cargos) c['id'] as int];

      bool esAnticipo(Map<String, dynamic> p) {
        final notas = p['notas'] as String? ?? '';
        return notas.startsWith(notaOrigenAnticipoReserva);
      }

      final pagosVinculados = <Map<String, dynamic>>[];
      if (cargoIds.isNotEmpty) {
        final marcas =
            List.generate(cargoIds.length, (i) => '\$${i + 1}').join(', ');
        final pagos = await tx.executeSql(
          'SELECT DISTINCT p.id, p.notas, p.creado_en FROM hosteleria_pagos p '
          'JOIN hosteleria_pago_aplicaciones a ON a.pago_id = p.id '
          'WHERE a.cuenta_id IN ($marcas) ORDER BY p.id',
          params: cargoIds,
        );
        pagosVinculados.addAll(pagos);
      }
      final hayAnticipos = pagosVinculados.any(esAnticipo);

      if (!hayAnticipos) {
        // Sin anticipos previos se conserva el comportamiento original:
        // revierte todos los pagos del cargo y borra los asientos creados.
        for (final p in pagosVinculados) {
          await _revertirPagoEnTx(tx, p['id'] as int);
        }
        final aplicacionesRestantes = await tx.executeSql(
          'SELECT a.id FROM hosteleria_pago_aplicaciones a '
          'JOIN hosteleria_cuentas c ON c.id = a.cuenta_id '
          "WHERE c.reserva_id = \$1 AND c.tipo = 'deuda' "
          "AND (c.descripcion LIKE 'Habitación %' "
          "OR c.descripcion LIKE 'Entrada anticipada %') LIMIT 1",
          params: [reservaId],
        );
        if (aplicacionesRestantes.isNotEmpty) {
          throw Exception(
              'No se pudo revertir el pago asociado al cargo del check-in.');
        }
        for (final id in cargoIds) {
          await tx.deleteById('hosteleria_cuentas', id);
        }
      } else {
        // Con anticipos se conserva el dinero recibido antes de ingresar:
        // solo se revierten los pagos hechos durante el check-in.
        for (final p in pagosVinculados) {
          if (esAnticipo(p)) continue;
          await _revertirPagoEnTx(tx, p['id'] as int);
        }
        final vuelveAReservada = !cancelarReserva && !checkinDirecto;
        final ahoraIso = DateTime.now().toIso8601String();
        for (final id in cargoIds) {
          final filas = await tx.executeSql(
            'SELECT descripcion, monto_original, pagado_en '
            'FROM hosteleria_cuentas WHERE id = \$1 LIMIT 1',
            params: [id],
          );
          if (filas.isEmpty) continue;
          final desc = filas.first['descripcion'] as String? ?? '';
          final original =
              (filas.first['monto_original'] as num?)?.toDouble() ?? 0.0;
          final ap = await tx.executeSql(
            'SELECT COALESCE(SUM(monto), 0) AS total '
            'FROM hosteleria_pago_aplicaciones WHERE cuenta_id = \$1',
            params: [id],
          );
          final aplicado = (ap.first['total'] as num?)?.toDouble() ?? 0.0;

          if (vuelveAReservada) {
            if (desc.startsWith('Entrada anticipada ')) {
              // La reserva vuelve a tener `cargo_anticipada = 0`.
              if (aplicado <= 0.005) {
                await tx.deleteById('hosteleria_cuentas', id);
              } else {
                await tx.updateById('hosteleria_cuentas', id, {
                  'monto': 0.0,
                  'monto_pendiente': 0.0,
                  'monto_original': aplicado,
                  'estado': CuentaEstado.pagada,
                  'pagado_en': filas.first['pagado_en'] ?? ahoraIso,
                });
              }
            } else {
              var restante = original - aplicado;
              if (restante < 0) restante = 0.0;
              final pagada = restante <= 0.005;
              const sufijo = ' · Pendiente por cancelar';
              final descBase = desc.endsWith(sufijo)
                  ? desc.substring(0, desc.length - sufijo.length)
                  : desc;
              await tx.updateById('hosteleria_cuentas', id, {
                'descripcion': descBase,
                'monto': restante,
                'monto_pendiente': restante,
                'estado': pagada ? CuentaEstado.pagada : CuentaEstado.pendiente,
                'pagado_en': pagada ? ahoraIso : null,
              });
            }
          } else {
            // Se cancela la reserva: queda asentado lo pagado de anticipo y
            // se cierra únicamente el saldo pendiente no cobrado.
            await tx.updateById('hosteleria_cuentas', id, {
              'monto': 0.0,
              'monto_pendiente': 0.0,
              'estado': CuentaEstado.pagada,
              'pagado_en': ahoraIso,
              'referencia': 'RESERVA-CANCELADA-$reservaId',
            });
          }
        }
      }

      final ahora = DateTime.now();
      await tx.updateById('hosteleria_reservas', reservaId, {
        'estado':
            (cancelarReserva || checkinDirecto) ? 'cancelada' : 'reservada',
        'hora_entrada': null,
        'hora_salida': null,
        'hora_limite': null,
        'entrada_anticipada': 0,
        'cargo_anticipada': 0.0,
        'excepcion_anticipada': 0,
        'updated_at': ahora.toIso8601String(),
      });
    });
  }

  /// Revierte un pago dentro de una transacción: elimina sus aplicaciones,
  /// restaura los saldos de las cuentas afectadas y borra el sobrante a favor
  /// generado por él (si sigue sin usar).
  Future<void> _revertirPagoEnTx(HostelDbBackend tx, int pagoId) async {
    final pagos = await tx.executeSql(
      'SELECT id, huesped_id, reserva_id, metodo, creado_en '
      'FROM hosteleria_pagos WHERE id = \$1 LIMIT 1',
      params: [pagoId],
    );
    if (pagos.isEmpty) return;
    final pago = pagos.first;
    final huespedId = pago['huesped_id'] as int;
    final reservaId = pago['reserva_id'] as int?;
    final creadoEn = pago['creado_en'] as String?;

    // El saldo a favor que genera un pago conserva en su descripción el método
    // y la fecha del pago, aunque luego otro cobro lo consuma y reescriba su
    // `pago_id`/`referencia`.
    final descFavor = 'Saldo a favor · Pago '
        '${MetodoPago.nombreDe(pago['metodo'] as String? ?? '')} · $creadoEn';
    final favores = await tx.executeSql(
      "SELECT id FROM hosteleria_cuentas "
      "WHERE huesped_id = \$1 AND tipo = 'favor' "
      'AND descripcion = \$2 '
      '${creadoEn != null ? 'AND creado_en = \$3' : 'AND creado_en IS NULL'} '
      '${reservaId != null ? 'AND reserva_id = \$${creadoEn != null ? 4 : 3}' : 'AND reserva_id IS NULL'}',
      params: [
        huespedId,
        descFavor,
        if (creadoEn != null) creadoEn,
        if (reservaId != null) reservaId,
      ],
    );
    for (final favor in favores) {
      final usos = await tx.executeSql(
        'SELECT id FROM hosteleria_pago_aplicaciones '
        'WHERE cuenta_id = \$1 LIMIT 1',
        params: [favor['id']],
      );
      if (usos.isNotEmpty) {
        throw Exception(
            'No se puede anular el check-in: un saldo a favor generado por '
            'su pago ya fue utilizado en otro cobro.');
      }
    }

    final aplicaciones = await tx.executeSql(
      'SELECT cuenta_id FROM hosteleria_pago_aplicaciones WHERE pago_id = \$1',
      params: [pagoId],
    );
    final cuentasAfectadas = <int>{
      for (final a in aplicaciones) a['cuenta_id'] as int,
    };

    await tx.executeCommand(
      'DELETE FROM hosteleria_pago_aplicaciones WHERE pago_id = \$1',
      params: [pagoId],
    );

    final ahora = DateTime.now().toIso8601String();
    for (final cuentaId in cuentasAfectadas) {
      await _recalcularCuentaEnTx(tx, cuentaId, ahora);
    }

    for (final favor in favores) {
      await tx.deleteById('hosteleria_cuentas', favor['id'] as int);
    }
    await tx.deleteById('hosteleria_pagos', pagoId);
  }

  /// Recalcula el pendiente de una cuenta a partir de sus aplicaciones
  /// restantes, conservando siempre su `monto_original`.
  Future<void> _recalcularCuentaEnTx(
    HostelDbBackend tx,
    int cuentaId,
    String ahora,
  ) async {
    final cuentas = await tx.executeSql(
      'SELECT monto, monto_original, pagado_en FROM hosteleria_cuentas '
      'WHERE id = \$1 LIMIT 1',
      params: [cuentaId],
    );
    if (cuentas.isEmpty) return;
    final c = cuentas.first;
    final monto = (c['monto'] as num?)?.toDouble() ?? 0.0;
    final original = (c['monto_original'] as num?)?.toDouble() ?? monto;
    final total = await tx.executeSql(
      'SELECT COALESCE(SUM(monto), 0) AS aplicado '
      'FROM hosteleria_pago_aplicaciones WHERE cuenta_id = \$1',
      params: [cuentaId],
    );
    final aplicado = (total.first['aplicado'] as num?)?.toDouble() ?? 0.0;
    var restante = original - aplicado;
    if (restante < 0) restante = 0.0;
    final pagada = restante <= 0.005;

    final ultima = await tx.executeSql(
      'SELECT a.pago_id, p.referencia '
      'FROM hosteleria_pago_aplicaciones a '
      'LEFT JOIN hosteleria_pagos p ON p.id = a.pago_id '
      'WHERE a.cuenta_id = \$1 ORDER BY a.id DESC LIMIT 1',
      params: [cuentaId],
    );
    final pagoId = ultima.isEmpty ? null : ultima.first['pago_id'] as int?;
    final referencia =
        ultima.isEmpty ? null : ultima.first['referencia'] as String?;

    await tx.updateById('hosteleria_cuentas', cuentaId, {
      'monto': restante,
      'monto_pendiente': restante,
      'estado': pagada ? CuentaEstado.pagada : CuentaEstado.pendiente,
      'pago_id': pagoId,
      'referencia': referencia,
      'pagado_en': pagada ? (c['pagado_en'] ?? ahora) : null,
    });
  }

  Future<void> eliminarReserva(int reservaId) async {
    await _db.deleteById('hosteleria_reservas', reservaId);
  }

  Future<List<HostelPersona>> getPersonasDeReserva(int reservaId) async {
    final rows = await _db.executeSql(
      'SELECT p.id AS persona_id, p.reserva_id, p.huesped_id, p.rol, h.* '
      'FROM hosteleria_reserva_personas p '
      'JOIN hosteleria_huespedes h ON h.id = p.huesped_id '
      'WHERE p.reserva_id = \$1 '
      "ORDER BY CASE p.rol WHEN 'titular' THEN 0 ELSE 1 END, h.nombre",
      params: [reservaId],
    );
    return [
      for (final r in rows)
        HostelPersona(
          id: r['persona_id'] as int,
          reservaId: r['reserva_id'] as int,
          huespedId: r['huesped_id'] as int,
          rol: r['rol'] as String,
          huesped: HostelHuesped.fromMap(r),
        ),
    ];
  }

  Future<List<HostelVehiculo>> getVehiculosDeReserva(int reservaId) async {
    final rows = await _db.executeSql(
      'SELECT * FROM hosteleria_vehiculos WHERE reserva_id = \$1 '
      'ORDER BY id',
      params: [reservaId],
    );
    return rows.map(HostelVehiculo.fromMap).toList();
  }

  /// Agrega un acompañante a una estancia ya creada (llega después).
  ///
  /// Valida la capacidad de la habitación contando titular + acompañantes.
  Future<void> agregarAcompananteAReserva({
    required int reservaId,
    required HostelHuesped acompanante,
    required int capacidadMax,
  }) async {
    final personas = await getPersonasDeReserva(reservaId);
    _validarCapacidad(personas.length + 1, capacidadMax);
    if (personas.any((p) => p.huespedId == acompanante.id)) {
      throw Exception('Ese acompañante ya está registrado en la estancia.');
    }
    await _db.insert('hosteleria_reserva_personas', {
      'reserva_id': reservaId,
      'huesped_id': acompanante.id,
      'rol': 'acompanante',
    });
  }

  /// Agrega un vehículo a una estancia ya creada (llega después).
  Future<void> agregarVehiculoAReserva({
    required int reservaId,
    required HostelVehiculoInput vehiculo,
  }) async {
    if (vehiculo.placa.trim().isEmpty) {
      throw Exception('Ingrese la placa del vehículo.');
    }
    await _insertVehiculos(_db, reservaId, [vehiculo]);
  }

  Future<HostelReserva?> _getReservaById(int id) async {
    final rows = await _db.executeSql(
      'SELECT r.*, h.nombre AS huesped_nombre, hab.numero AS habitacion_numero, '
      'g.nombre AS grupo_nombre, $_personasAlojadasSubquery '
      'FROM hosteleria_reservas r '
      'JOIN hosteleria_huespedes h ON h.id = r.huesped_id '
      'JOIN habitaciones hab ON hab.id = r.habitacion_id '
      'LEFT JOIN hosteleria_grupos g ON g.id = r.grupo_id '
      'WHERE r.id = \$1',
      params: [id],
    );
    if (rows.isEmpty) return null;
    return HostelReserva.fromMap(rows.first);
  }

  // -------------------------------------------------------------------
  // Helpers internos
  // -------------------------------------------------------------------

  Future<void> _insertPersonas(
    HostelDbBackend tx,
    int reservaId,
    HostelHuesped titular,
    List<HostelHuesped> acompanantes,
  ) async {
    await tx.insert('hosteleria_reserva_personas', {
      'reserva_id': reservaId,
      'huesped_id': titular.id,
      'rol': 'titular',
    });
    for (final a in acompanantes) {
      await tx.insert('hosteleria_reserva_personas', {
        'reserva_id': reservaId,
        'huesped_id': a.id,
        'rol': 'acompanante',
      });
    }
  }

  Future<void> _insertVehiculos(
    HostelDbBackend tx,
    int reservaId,
    List<HostelVehiculoInput> vehiculos,
  ) async {
    for (final v in vehiculos) {
      if (v.placa.trim().isEmpty) continue;
      await tx.insert('hosteleria_vehiculos', {
        'reserva_id': reservaId,
        'placa': v.placa.trim().toUpperCase(),
        'modelo': _limpiar(v.modelo),
      });
    }
  }

  void _validarCapacidad(int personas, int capacidadMax) {
    if (capacidadMax > 0 && personas > capacidadMax) {
      throw Exception(
        'La habitación permite máximo $capacidadMax persona(s) '
        'y se intentó registrar $personas.',
      );
    }
  }

  static String? _limpiar(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  static String? _fechaSql(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';

  static DateTime? _aFecha(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString())?.toLocal();
  }

  // -------------------------------------------------------------------
  // Primera toma del sistema (carga inicial de estados y saldos)
  // -------------------------------------------------------------------

  /// Estado inicial guardado por habitación (primera toma del sistema).
  ///
  /// Devuelve una fila por habitación; si aún no tiene fila de apertura, se
  /// devuelve con valores por defecto (libre, sin nombre, sin saldo).
  Future<List<AperturaInicialItem>> getAperturaInicial() async {
    try {
      final filas = await _db.executeSql('''
        SELECT h.id AS habitacion_id, h.numero, h.tipo, h.estado AS estado_actual,
               COALESCE(a.estado_operativo, h.estado) AS estado_operativo,
               a.huesped_referencia,
               COALESCE(a.tipo_saldo, 'ninguno') AS tipo_saldo,
               COALESCE(a.monto_saldo, 0) AS monto_saldo,
               a.fecha_entrada,
               a.fecha_salida
        FROM habitaciones h
        LEFT JOIN hosteleria_apertura_inicial a ON a.habitacion_id = h.id
        WHERE h.activo = 1
        ORDER BY h.numero
      ''');
      return filas
          .map((f) => AperturaInicialItem(
                habitacionId: (f['habitacion_id'] as num).toInt(),
                numero: f['numero'] as String,
                tipo: f['tipo'] as String?,
                estadoActual:
                    f['estado_actual'] as String? ?? EstadoHabitacion.libre,
                estadoOperativo:
                    f['estado_operativo'] as String? ?? EstadoHabitacion.libre,
                huespedReferencia: f['huesped_referencia'] as String?,
                tipoSaldo: _tipoSaldoDesdeDb(f['tipo_saldo'] as String?),
                montoSaldo: (f['monto_saldo'] as num?)?.toDouble() ?? 0,
                fechaEntrada: _aFecha(f['fecha_entrada']),
                fechaSalida: _aFecha(f['fecha_salida']),
              ))
          .toList();
    } catch (_) {
      return _getAperturaInicialSinTabla();
    }
  }

  Future<bool> _tablaAperturaInicialExiste(HostelDbBackend db) async {
    try {
      final filas = await db.executeSql(
        "SELECT to_regclass('public.hosteleria_apertura_inicial') AS nombre",
      );
      return filas.isNotEmpty && filas.first['nombre'] != null;
    } catch (_) {
      try {
        final filas = await db.executeSql(
          "SELECT name FROM sqlite_master "
          "WHERE type = 'table' AND name = 'hosteleria_apertura_inicial'",
        );
        return filas.isNotEmpty;
      } catch (_) {
        return false;
      }
    }
  }

  Future<List<AperturaInicialItem>> _getAperturaInicialSinTabla() async {
    final filas = await _db.executeSql('''
      SELECT h.id AS habitacion_id, h.numero, h.tipo,
             h.estado AS estado_actual, h.estado AS estado_operativo,
             r.fecha_inicio, r.fecha_fin, r.notas,
             c.tipo AS tipo_saldo,
             COALESCE(c.monto_pendiente, 0) AS monto_saldo
      FROM habitaciones h
      LEFT JOIN hosteleria_reservas r ON r.habitacion_id = h.id
        AND r.estado = 'ocupada'
        AND r.id = (
          SELECT MAX(r2.id) FROM hosteleria_reservas r2
          WHERE r2.habitacion_id = h.id AND r2.estado = 'ocupada'
        )
      LEFT JOIN hosteleria_cuentas c ON c.reserva_id = r.id
        AND c.descripcion = 'Primera toma del sistema'
        AND c.estado = 'pendiente'
      WHERE h.activo = 1
      ORDER BY h.numero
    ''');
    return filas.map((f) {
      final notas = f['notas'] as String? ?? '';
      const marca = ' · Referencia: ';
      final pos = notas.indexOf(marca);
      final referencia = pos >= 0 ? notas.substring(pos + marca.length) : null;
      final estadoFisico =
          f['estado_actual'] as String? ?? EstadoHabitacion.libre;
      return AperturaInicialItem(
        habitacionId: (f['habitacion_id'] as num).toInt(),
        numero: f['numero'] as String,
        tipo: f['tipo'] as String?,
        estadoActual: estadoFisico,
        estadoOperativo: f['fecha_inicio'] != null ? 'ocupada' : estadoFisico,
        huespedReferencia: referencia,
        tipoSaldo: _tipoSaldoDesdeDb(f['tipo_saldo'] as String?),
        montoSaldo: (f['monto_saldo'] as num?)?.toDouble() ?? 0,
        fechaEntrada: _aFecha(f['fecha_inicio']),
        fechaSalida: _aFecha(f['fecha_fin']),
      );
    }).toList();
  }

  /// Obtiene (y crea si no existe) el huésped genérico usado como referencia
  /// para las tomas iniciales. El nombre real del huésped no se guarda en
  /// `hosteleria_huespedes`: solo queda como referencia en
  /// `hosteleria_apertura_inicial.huesped_referencia` y en
  /// `hosteleria_reservas.notas`.
  Future<int> getOcrearHuespedReferencia() => _getOcrearHuespedReferencia(_db);

  Future<int> _getOcrearHuespedReferencia(HostelDbBackend db) async {
    const nombreReferencia = 'Referencia apertura inicial';
    final filas = await db.executeSql(
      'SELECT id FROM hosteleria_huespedes WHERE nombre = \$1 LIMIT 1',
      params: [nombreReferencia],
    );
    if (filas.isNotEmpty) return (filas.first['id'] as num).toInt();
    final ahora = DateTime.now().toIso8601String();
    final id = await db.insert('hosteleria_huespedes', {
      'nombre': nombreReferencia,
      'apellido': null,
      'tipo_documento': null,
      'numero_documento': null,
      'fecha_nacimiento': null,
      'estado_civil': null,
      'nacionalidad': null,
      'profesion': null,
      'procedencia': null,
      'destino': null,
      'telefono': null,
      'correo': null,
      'notas':
          'Huésped genérico de referencia para la primera toma del sistema.',
      'cedula': null,
      'creado_en': ahora,
      'updated_at': ahora,
    });
    return id;
  }

  /// Guarda la primera toma del sistema:
  /// - estado operativo de cada habitación,
  /// - nombre de referencia del huésped (ocupadas),
  /// - saldo inicial a favor / deuda como asiento de cuenta.
  ///
  /// Todo se escribe sobre un huésped genérico de referencia para no crear
  /// huéspedes reales en `hosteleria_huespedes`.
  Future<void> guardarAperturaInicial(
    List<AperturaInicialItem> items,
    int usuarioId,
  ) async {
    final conTablaApertura = await _tablaAperturaInicialExiste(_db);
    final necesitaHuespedRef = items.any((i) =>
        (i.estadoOperativo == 'ocupada' &&
            (i.huespedReferencia ?? '').trim().isNotEmpty) ||
        (i.tipoSaldo != TipoSaldoApertura.ninguno && i.montoSaldo > 0));
    final ahora = DateTime.now();
    await _db.transaction((tx) async {
      final huespedRefId =
          necesitaHuespedRef ? await _getOcrearHuespedReferencia(tx) : null;
      for (final item in items) {
        final estadoFisico = item.estadoOperativo == 'ocupada'
            ? EstadoHabitacion.libre
            : item.estadoOperativo;
        await tx.updateById('habitaciones', item.habitacionId, {
          'estado': estadoFisico,
          'estado_notas': 'Primera toma del sistema',
          'estado_actualizado_en': ahora.toIso8601String(),
        });

        if (conTablaApertura) {
          final existe = await tx.executeSql(
            'SELECT id FROM hosteleria_apertura_inicial WHERE habitacion_id = \$1',
            params: [item.habitacionId],
          );
          final datosApertura = {
            'estado_operativo': item.estadoOperativo,
            'huesped_referencia': item.huespedReferencia,
            'tipo_saldo': item.tipoSaldo.name,
            'monto_saldo': item.montoSaldo,
            'fecha_entrada': item.fechaEntrada == null
                ? null
                : '${item.fechaEntrada!.year.toString().padLeft(4, '0')}-'
                    '${item.fechaEntrada!.month.toString().padLeft(2, '0')}-'
                    '${item.fechaEntrada!.day.toString().padLeft(2, '0')}',
            'fecha_salida': item.fechaSalida == null
                ? null
                : '${item.fechaSalida!.year.toString().padLeft(4, '0')}-'
                    '${item.fechaSalida!.month.toString().padLeft(2, '0')}-'
                    '${item.fechaSalida!.day.toString().padLeft(2, '0')}',
            'creado_por': usuarioId,
            'creado_en': ahora.toIso8601String(),
          };
          if (existe.isEmpty) {
            await tx.insert('hosteleria_apertura_inicial', {
              'habitacion_id': item.habitacionId,
              ...datosApertura,
            });
          } else {
            await tx.updateById(
              'hosteleria_apertura_inicial',
              (existe.first['id'] as num).toInt(),
              datosApertura,
            );
          }
        }

        int? reservaId;
        final referencia = (item.huespedReferencia ?? '').trim();
        if (item.estadoOperativo == 'ocupada' && referencia.isNotEmpty) {
          final fechaEnt = item.fechaEntrada ?? ahora;
          final fechaSal = item.fechaSalida ?? fechaEnt;
          final fechaIniSql = '${fechaEnt.year.toString().padLeft(4, '0')}-'
              '${fechaEnt.month.toString().padLeft(2, '0')}-'
              '${fechaEnt.day.toString().padLeft(2, '0')}';
          final fechaFinSql = '${fechaSal.year.toString().padLeft(4, '0')}-'
              '${fechaSal.month.toString().padLeft(2, '0')}-'
              '${fechaSal.day.toString().padLeft(2, '0')}';
          final existente = await tx.executeSql(
            'SELECT id FROM hosteleria_reservas WHERE habitacion_id = \$1 '
            'AND estado = \'ocupada\' LIMIT 1',
            params: [item.habitacionId],
          );
          final notas = 'Primera toma del sistema · Referencia: $referencia';
          final idReserva = existente.isEmpty
              ? await tx.insert('hosteleria_reservas', {
                  'habitacion_id': item.habitacionId,
                  'huesped_id': huespedRefId,
                  'fecha_inicio': fechaIniSql,
                  'fecha_fin': fechaFinSql,
                  'estado': 'ocupada',
                  'modalidad': 'noche',
                  'notas': notas,
                  'creado_en': ahora.toIso8601String(),
                  'updated_at': ahora.toIso8601String(),
                })
              : (existente.first['id'] as num).toInt();
          reservaId = idReserva;
          await tx.updateById('hosteleria_reservas', idReserva, {
            'fecha_inicio': fechaIniSql,
            'fecha_fin': fechaFinSql,
            'notas': notas,
            'updated_at': ahora.toIso8601String(),
          });
        } else if (item.estadoOperativo != 'ocupada') {
          final activa = await tx.executeSql(
            'SELECT id FROM hosteleria_reservas WHERE habitacion_id = \$1 '
            'AND estado = \'ocupada\' LIMIT 1',
            params: [item.habitacionId],
          );
          for (final fila in activa) {
            await tx.updateById(
              'hosteleria_reservas',
              (fila['id'] as num).toInt(),
              {'estado': 'cancelada', 'updated_at': ahora.toIso8601String()},
            );
          }
        }

        if (item.tipoSaldo != TipoSaldoApertura.ninguno &&
            item.montoSaldo > 0 &&
            huespedRefId != null) {
          final yaTiene = await tx.executeSql(
            'SELECT id FROM hosteleria_cuentas WHERE reserva_id = \$1 '
            'AND tipo = \$2 AND estado = \'pendiente\' '
            'AND descripcion = \$3 LIMIT 1',
            params: [
              reservaId ?? item.habitacionId,
              item.tipoSaldo.name,
              'Primera toma del sistema',
            ],
          );
          if (yaTiene.isEmpty) {
            await tx.insert('hosteleria_cuentas', {
              'huesped_id': huespedRefId,
              'reserva_id': reservaId,
              'tipo': item.tipoSaldo.name,
              'descripcion': 'Primera toma del sistema',
              'monto': item.montoSaldo,
              'monto_original': item.montoSaldo,
              'monto_pendiente': item.montoSaldo,
              'estado': 'pendiente',
              'creado_en': ahora.toIso8601String(),
            });
          }
        }
      }
    });
  }

  TipoSaldoApertura _tipoSaldoDesdeDb(String? v) => switch (v) {
        'favor' => TipoSaldoApertura.favor,
        'deuda' => TipoSaldoApertura.deuda,
        _ => TipoSaldoApertura.ninguno,
      };
}
