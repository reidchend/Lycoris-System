/// Repositorio de reportes de Hostelería: ocupación, ingresos y estadísticas.
///
/// Consultas agregadas sobre `hosteleria_reservas`, `habitaciones`,
/// `tipos_habitacion` y `hosteleria_cuentas`.
library;

import '../../../core/models/hosteleria_models.dart';
import 'hostel_db_backend.dart';
/// Models for the hostel guest book (libro de huéspedes).
import 'hostel_libro_huespedes.dart';
import 'metodo_pago_models.dart';

class HostelReporteRepository {
  HostelReporteRepository(this._db);

  final HostelDbBackend _db;

  // -------------------------------------------------------------------
  // Ocupación
  // -------------------------------------------------------------------

  /// % de ocupación por día en un rango.
  ///
  /// Para cada día: (habitaciones con reserva activa ese día / total habitaciones activas) * 100.
  Future<List<OcupacionDia>> ocupacionPorDia({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final totalHabitaciones = await _db.executeSql(
      'SELECT COUNT(*) AS total FROM habitaciones WHERE activo = 1',
    );
    final total = (totalHabitaciones.first['total'] as num?)?.toInt() ?? 0;
    if (total == 0) return const [];

    final rows = await _db.executeSql('''
      SELECT
        d.dia::date AS dia,
        COUNT(DISTINCT r.habitacion_id) AS ocupadas
      FROM generate_series(\$1, \$2, '1 day') AS d(dia)
      LEFT JOIN hosteleria_reservas r
        ON r.estado IN ('reservada', 'ocupada')
        AND r.fecha_inicio <= d.dia::date
        AND r.fecha_fin >= d.dia::date
      GROUP BY d.dia
      ORDER BY d.dia
    ''', params: [
      _fechaSql(desde),
      _fechaSql(hasta),
    ]);

    return rows.map((r) {
      final ocupadas = (r['ocupadas'] as num?)?.toInt() ?? 0;
      final pct = total > 0 ? (ocupadas / total * 100) : 0.0;
      return OcupacionDia(
        dia: _parseDate(r['dia']) ?? desde,
        totalHabitaciones: total,
        ocupadas: ocupadas,
        porcentaje: pct,
      );
    }).toList();
  }

  /// % de ocupación por semana (agrupando 7 días).
  Future<List<OcupacionSemana>> ocupacionPorSemana({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final dias = await ocupacionPorDia(desde: desde, hasta: hasta);
    final porSemana = <DateTime, List<OcupacionDia>>{};
    for (final d in dias) {
      final lunes = d.dia.subtract(Duration(days: d.dia.weekday - 1));
      (porSemana[lunes] ??= []).add(d);
    }
    return porSemana.entries.map((e) {
      final diasSemana = e.value;
      final prom = diasSemana.isEmpty
          ? 0.0
          : diasSemana.map((d) => d.porcentaje).reduce((a, b) => a + b) /
              diasSemana.length;
      return OcupacionSemana(
        semanaInicio: e.key,
        promedioOcupacion: prom,
        dias: diasSemana,
      );
    }).toList()
      ..sort((a, b) => a.semanaInicio.compareTo(b.semanaInicio));
  }

  /// % de ocupación por mes.
  Future<List<OcupacionMes>> ocupacionPorMes({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final dias = await ocupacionPorDia(desde: desde, hasta: hasta);
    final porMes = <String, List<OcupacionDia>>{};
    for (final d in dias) {
      final key = '${d.dia.year}-${d.dia.month.toString().padLeft(2, '0')}';
      (porMes[key] ??= []).add(d);
    }
    return porMes.entries.map((e) {
      final diasMes = e.value;
      final prom = diasMes.isEmpty
          ? 0.0
          : diasMes.map((d) => d.porcentaje).reduce((a, b) => a + b) /
              diasMes.length;
      final partes = e.key.split('-');
      return OcupacionMes(
        ano: int.parse(partes[0]),
        mes: int.parse(partes[1]),
        promedioOcupacion: prom,
        dias: diasMes,
      );
    }).toList()
      ..sort((a, b) =>
          (a.ano * 12 + a.mes).compareTo(b.ano * 12 + b.mes));
  }

  // -------------------------------------------------------------------
  // Ingresos
  // -------------------------------------------------------------------

  /// Ingresos por tipo de habitación en un rango.
  ///
  /// Suma los cargos de `hosteleria_cuentas` (tipo='deuda') vinculados a
  /// reservas finalizadas/ocupadas, agrupados por `tipos_habitacion.nombre`.
  Future<List<IngresoPorTipo>> ingresosPorTipo({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final rows = await _db.executeSql('''
      SELECT
        th.nombre AS tipo,
        COUNT(DISTINCT r.id) AS estancias,
        COALESCE(SUM(c.monto), 0) AS total
      FROM hosteleria_cuentas c
      JOIN hosteleria_reservas r ON r.id = c.reserva_id
      JOIN habitaciones h ON h.id = r.habitacion_id
      JOIN tipos_habitacion th ON th.id = h.tipo_id
      WHERE c.tipo = 'deuda'
        AND r.estado IN ('ocupada', 'finalizada')
        AND r.fecha_inicio >= \$1 AND r.fecha_fin <= \$2
      GROUP BY th.nombre
      ORDER BY total DESC
    ''', params: [_fechaSql(desde), _fechaSql(hasta)]);

    return rows.map((r) => IngresoPorTipo(
          tipo: r['tipo'] as String,
          estancias: (r['estancias'] as num?)?.toInt() ?? 0,
          total: (r['total'] as num?)?.toDouble() ?? 0.0,
        )).toList();
  }

  /// Ingresos por modalidad (noche vs horas/OP).
  Future<List<IngresoPorModalidad>> ingresosPorModalidad({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final rows = await _db.executeSql('''
      SELECT
        r.modalidad,
        COUNT(DISTINCT r.id) AS estancias,
        COALESCE(SUM(c.monto), 0) AS total
      FROM hosteleria_cuentas c
      JOIN hosteleria_reservas r ON r.id = c.reserva_id
      WHERE c.tipo = 'deuda'
        AND r.estado IN ('ocupada', 'finalizada')
        AND r.fecha_inicio >= \$1 AND r.fecha_fin <= \$2
      GROUP BY r.modalidad
      ORDER BY total DESC
    ''', params: [_fechaSql(desde), _fechaSql(hasta)]);

    return rows.map((r) => IngresoPorModalidad(
          modalidad: ModalidadEstancia.fromDb(r['modalidad'] as String?),
          estancias: (r['estancias'] as num?)?.toInt() ?? 0,
          total: (r['total'] as num?)?.toDouble() ?? 0.0,
        )).toList();
  }

  /// Ingresos por día (para gráfico de línea).
  Future<List<IngresoDia>> ingresosPorDia({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final rows = await _db.executeSql('''
      SELECT
        r.fecha_inicio::date AS dia,
        COUNT(DISTINCT r.id) AS estancias,
        COALESCE(SUM(c.monto), 0) AS total
      FROM hosteleria_cuentas c
      JOIN hosteleria_reservas r ON r.id = c.reserva_id
      WHERE c.tipo = 'deuda'
        AND r.estado IN ('ocupada', 'finalizada')
        AND r.fecha_inicio >= \$1 AND r.fecha_fin <= \$2
      GROUP BY r.fecha_inicio
      ORDER BY r.fecha_inicio
    ''', params: [_fechaSql(desde), _fechaSql(hasta)]);

    return rows.map((r) => IngresoDia(
          dia: _parseDate(r['dia']) ?? desde,
          estancias: (r['estancias'] as num?)?.toInt() ?? 0,
          total: (r['total'] as num?)?.toDouble() ?? 0.0,
        )).toList();
  }

  /// KPIs principales del periodo.
  Future<KpisPeriodo> kpisPeriodo({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final totalHabitaciones = await _db.executeSql(
      'SELECT COUNT(*) AS total FROM habitaciones WHERE activo = 1',
    );
    final totalHab = (totalHabitaciones.first['total'] as num?)?.toInt() ?? 0;

    final dias = await ocupacionPorDia(desde: desde, hasta: hasta);
    final ocupacionPromedio = dias.isEmpty
        ? 0.0
        : dias.map((d) => d.porcentaje).reduce((a, b) => a + b) / dias.length;

    final ingresosRows = await _db.executeSql('''
      SELECT
        COUNT(DISTINCT r.id) AS total_estancias,
        COALESCE(SUM(c.monto), 0) AS ingresos_totales,
        COALESCE(AVG(c.monto), 0) AS ticket_promedio
      FROM hosteleria_cuentas c
      JOIN hosteleria_reservas r ON r.id = c.reserva_id
      WHERE c.tipo = 'deuda'
        AND r.estado IN ('ocupada', 'finalizada')
        AND r.fecha_inicio >= \$1 AND r.fecha_fin <= \$2
    ''', params: [_fechaSql(desde), _fechaSql(hasta)]);
    final ir = ingresosRows.first;
    final totalEstancias = (ir['total_estancias'] as num?)?.toInt() ?? 0;
    final ingresosTotales = (ir['ingresos_totales'] as num?)?.toDouble() ?? 0.0;
    final ticketPromedio = (ir['ticket_promedio'] as num?)?.toDouble() ?? 0.0;

    // RevPAR = Ingresos totales / (habitaciones * días del periodo)
    final diasPeriodo = hasta.difference(desde).inDays + 1;
    final revpar = totalHab > 0 && diasPeriodo > 0
        ? ingresosTotales / (totalHab * diasPeriodo)
        : 0.0;

    // ADR = Ingresos totales / estancias
    final adr = totalEstancias > 0 ? ingresosTotales / totalEstancias : 0.0;

    return KpisPeriodo(
      desde: desde,
      hasta: hasta,
      totalHabitaciones: totalHab,
      diasPeriodo: diasPeriodo,
      ocupacionPromedio: ocupacionPromedio,
      totalEstancias: totalEstancias,
      ingresosTotales: ingresosTotales,
      adr: adr,
      revpar: revpar,
      ticketPromedio: ticketPromedio,
    );
  }

  /// Top 10 huéspedes por gasto en el periodo.
  Future<List<TopHuesped>> topHuespedes({
    required DateTime desde,
    required DateTime hasta,
    int limit = 10,
  }) async {
    final rows = await _db.executeSql('''
      SELECT
        h.id AS huesped_id,
        h.nombre,
        COUNT(DISTINCT r.id) AS estancias,
        COALESCE(SUM(c.monto), 0) AS total_gasto
      FROM hosteleria_cuentas c
      JOIN hosteleria_reservas r ON r.id = c.reserva_id
      JOIN hosteleria_huespedes h ON h.id = r.huesped_id
      WHERE c.tipo = 'deuda'
        AND r.estado IN ('ocupada', 'finalizada')
        AND r.fecha_inicio >= \$1 AND r.fecha_fin <= \$2
      GROUP BY h.id, h.nombre
      ORDER BY total_gasto DESC
      LIMIT \$3
    ''', params: [_fechaSql(desde), _fechaSql(hasta), limit]);

    return rows.map((r) => TopHuesped(
          huespedId: (r['huesped_id'] as num?)?.toInt() ?? 0,
          nombre: r['nombre'] as String,
          estancias: (r['estancias'] as num?)?.toInt() ?? 0,
          totalGasto: (r['total_gasto'] as num?)?.toDouble() ?? 0.0,
        )).toList();
  }

  /// Ingresos por grupo (empresas/eventos).
  Future<List<IngresoPorGrupo>> ingresosPorGrupo({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final rows = await _db.executeSql('''
      SELECT
        g.id AS grupo_id,
        g.nombre AS grupo,
        COUNT(DISTINCT r.id) AS estancias,
        COALESCE(SUM(c.monto), 0) AS total
      FROM hosteleria_cuentas c
      JOIN hosteleria_reservas r ON r.id = c.reserva_id
      JOIN hosteleria_grupos g ON g.id = r.grupo_id
      WHERE c.tipo = 'deuda'
        AND r.estado IN ('ocupada', 'finalizada')
        AND r.fecha_inicio >= \$1 AND r.fecha_fin <= \$2
      GROUP BY g.id, g.nombre
      ORDER BY total DESC
    ''', params: [_fechaSql(desde), _fechaSql(hasta)]);

    return rows.map((r) => IngresoPorGrupo(
          grupoId: (r['grupo_id'] as num?)?.toInt() ?? 0,
          grupo: r['grupo'] as String,
          estancias: (r['estancias'] as num?)?.toInt() ?? 0,
          total: (r['total'] as num?)?.toDouble() ?? 0.0,
        )).toList();
  }

  /// Reporte diario de huéspedes: check-ins, check-outs y huéspedes en casa
  /// en un rango de fechas. Incluye todos los datos del huésped y estancia.
  ///
  /// Consulta simple y robusta: una sola pasada sobre las reservas con
  /// subconsultas para acompañantes y vehículos, evitando GROUP_CONCAT y
  /// múltiples LEFT JOIN que pueden causar filas duplicadas o fallar en
  /// SQLite. No hay consultas N+1: los acompañantes y vehículos se traen en
  /// dos consultas adicionales con WHERE IN.
  Future<List<HuespedDiario>> huespedesDiarios({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    // 1. Reservas principales con datos de pagos y deudas
    final rows = await _db.executeSql('''
      SELECT
        r.id AS reserva_id,
        r.fecha_inicio,
        r.fecha_fin,
        r.hora_entrada,
        r.hora_salida,
        r.entrada_anticipada,
        r.cargo_anticipada,
        r.excepcion_anticipada,
        r.estado,
        r.modalidad,
        r.bloque_horas,
        h.numero AS habitacion_numero,
        th.nombre AS habitacion_tipo,
        hues.id AS huesped_id,
        hues.nombre AS huesped_nombre,
        hues.apellido,
        hues.tipo_documento,
        hues.numero_documento,
        hues.telefono,
        hues.nacionalidad,
        hues.procedencia,
        hues.destino,
        hues.notas AS huesped_notas,
        r.notas AS reserva_notas,
        r.grupo_id,
        g.nombre AS grupo_nombre,
        COALESCE(pagos.total, 0) AS total_cobrado_turno,
        COALESCE(deudas.pendiente, 0) AS saldo_pendiente
      FROM hosteleria_reservas r
      JOIN habitaciones h ON h.id = r.habitacion_id
      LEFT JOIN tipos_habitacion th ON th.id = h.tipo_id
      JOIN hosteleria_huespedes hues ON hues.id = r.huesped_id
      LEFT JOIN hosteleria_grupos g ON g.id = r.grupo_id
      LEFT JOIN (
        SELECT reserva_id, SUM(monto) AS total
        FROM hosteleria_pagos
        WHERE sesion_id IS NOT NULL AND reserva_id IS NOT NULL
        GROUP BY reserva_id
      ) pagos ON pagos.reserva_id = r.id
      LEFT JOIN (
        SELECT reserva_id, SUM(monto_pendiente) AS pendiente
        FROM hosteleria_cuentas
        WHERE tipo = 'deuda' AND estado = 'pendiente' AND reserva_id IS NOT NULL
        GROUP BY reserva_id
      ) deudas ON deudas.reserva_id = r.id
      WHERE r.fecha_inicio <= \$2 AND r.fecha_fin >= \$1
      ORDER BY r.fecha_inicio, h.numero
    ''', params: [_fechaSql(desde), _fechaSql(hasta)]);

    final reservasIds = rows.map((r) => r['reserva_id'] as int).toSet();

    // 2. Acompañantes de todas las reservas de una sola consulta
    final acompanantesPorReserva = <int, List<AcompananteReporte>>{};
    if (reservasIds.isNotEmpty) {
      final listaIds = reservasIds.toList();
      // Placeholders estilo PostgreSQL ($1, $2, ...); el backend SQLite los
      // traduce a '?'. Usar '$e' dejaba literales inválidos en el SQL.
      final placeholders =
          List.generate(listaIds.length, (i) => '\$${i + 1}').join(', ');
      final params = listaIds;

      final acompanantes = await _db.executeSql('''
        SELECT p.reserva_id,
               h.id AS huesped_id,
               h.nombre,
               h.apellido,
               h.tipo_documento,
               h.numero_documento,
               h.telefono,
               h.nacionalidad
        FROM hosteleria_reserva_personas p
        JOIN hosteleria_huespedes h ON h.id = p.huesped_id
        WHERE p.rol = 'acompanante'
          AND p.reserva_id IN ($placeholders)
        ORDER BY p.reserva_id, h.nombre
      ''', params: params);

      for (final a in acompanantes) {
        final rid = a['reserva_id'] as int;
        (acompanantesPorReserva[rid] ??= []).add(AcompananteReporte(
          huespedId: (a['huesped_id'] as num?)?.toInt() ?? 0,
          nombre: a['nombre'] as String? ?? '',
          apellido: a['apellido'] as String?,
          tipoDocumento: a['tipo_documento'] as String?,
          numeroDocumento: a['numero_documento'] as String?,
          telefono: a['telefono'] as String?,
          nacionalidad: a['nacionalidad'] as String?,
        ));
      }
    }

    // 3. Vehículos de todas las reservas de una sola consulta
    final vehiculosPorReserva = <int, List<VehiculoReporte>>{};
    if (reservasIds.isNotEmpty) {
      final listaIds = reservasIds.toList();
      // Placeholders estilo PostgreSQL ($1, $2, ...); el backend SQLite los
      // traduce a '?'. Usar '$e' dejaba literales inválidos en el SQL.
      final placeholders =
          List.generate(listaIds.length, (i) => '\$${i + 1}').join(', ');
      final params = listaIds;

      final vehiculos = await _db.executeSql('''
        SELECT reserva_id, placa, modelo
        FROM hosteleria_vehiculos
        WHERE reserva_id IN ($placeholders)
        ORDER BY reserva_id, placa
      ''', params: params);

      for (final v in vehiculos) {
        final rid = v['reserva_id'] as int;
        (vehiculosPorReserva[rid] ??= []).add(VehiculoReporte(
          placa: v['placa'] as String? ?? '',
          modelo: v['modelo'] as String?,
        ));
      }
    }

    return rows.map((r) {
      final reservaId = r['reserva_id'] as int;
      return HuespedDiario(
        reservaId: reservaId,
        fechaInicio: _parseDate(r['fecha_inicio']) ?? DateTime.now(),
        fechaFin: _parseDate(r['fecha_fin']) ?? DateTime.now(),
        horaEntrada: _parseDate(r['hora_entrada']),
        horaSalida: _parseDate(r['hora_salida']),
        entradaAnticipada: (r['entrada_anticipada'] as num?) == 1,
        cargoAnticipada: (r['cargo_anticipada'] as num?)?.toDouble() ?? 0,
        excepcionAnticipada: (r['excepcion_anticipada'] as num?) == 1,
        estado: r['estado'] as String? ?? '',
        modalidad: r['modalidad'] as String? ?? 'noche',
        bloqueHoras: (r['bloque_horas'] as num?)?.toInt(),
        habitacionNumero: r['habitacion_numero'] as String? ?? '',
        habitacionTipo: r['habitacion_tipo'] as String? ?? '',
        huespedId: (r['huesped_id'] as num?)?.toInt() ?? 0,
        huespedNombre: r['huesped_nombre'] as String? ?? '',
        huespedApellido: r['apellido'] as String?,
        huespedTipoDocumento: r['tipo_documento'] as String?,
        huespedNumeroDocumento: r['numero_documento'] as String?,
        huespedTelefono: r['telefono'] as String?,
        huespedNacionalidad: r['nacionalidad'] as String?,
        huespedNotas: r['huesped_notas'] as String?,
        reservaNotas: r['reserva_notas'] as String?,
        grupoId: (r['grupo_id'] as num?)?.toInt(),
        grupoNombre: r['grupo_nombre'] as String?,
        acompanantes: acompanantesPorReserva[reservaId] ?? const [],
        vehiculos: vehiculosPorReserva[reservaId] ?? const [],
        totalCobradoTurno: (r['total_cobrado_turno'] as num?)?.toDouble() ?? 0,
        saldoPendiente: (r['saldo_pendiente'] as num?)?.toDouble() ?? 0,
      );
    }).toList();
  }

  /// Reservas/habitaciones vendidas u ocupadas durante un turno.
  ///
  /// Incluye reservas que recibieron un pago en la sesión [sesionId] o que
  /// fueron creadas dentro de la ventana [desde]..[hasta]. Sirve para el
  /// "historial del turno" que ve el recepcionista en Hostelería.
  Future<List<ReservaTurnoResumen>> reservasDelTurno({
    required int sesionId,
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final rows = await _db.executeSql('''
      SELECT
        r.id AS reserva_id,
        r.fecha_inicio,
        r.fecha_fin,
        r.hora_entrada,
        r.hora_salida,
        r.estado,
        r.modalidad,
        r.bloque_horas,
        r.creado_en,
        h.numero AS habitacion_numero,
        th.nombre AS habitacion_tipo,
        hues.nombre AS huesped_nombre,
        hues.apellido,
        COALESCE(pagos.total, 0) AS total_cobrado_turno,
        COALESCE(pagos.cantidad, 0) AS cobros_turno,
        COALESCE(deudas.pendiente, 0) AS saldo_pendiente
      FROM hosteleria_reservas r
      JOIN habitaciones h ON h.id = r.habitacion_id
      LEFT JOIN tipos_habitacion th ON th.id = h.tipo_id
      JOIN hosteleria_huespedes hues ON hues.id = r.huesped_id
      LEFT JOIN (
        SELECT reserva_id,
               SUM(monto) AS total,
               COUNT(*) AS cantidad
        FROM hosteleria_pagos
        WHERE sesion_id = \$1 AND reserva_id IS NOT NULL
        GROUP BY reserva_id
      ) pagos ON pagos.reserva_id = r.id
      LEFT JOIN (
        SELECT reserva_id, SUM(monto_pendiente) AS pendiente
        FROM hosteleria_cuentas
        WHERE tipo = 'deuda' AND estado = 'pendiente' AND reserva_id IS NOT NULL
        GROUP BY reserva_id
      ) deudas ON deudas.reserva_id = r.id
      WHERE r.estado != 'cancelada'
        AND (
          pagos.reserva_id IS NOT NULL
          OR (r.creado_en >= \$2 AND r.creado_en <= \$3)
          OR (deudas.pendiente > 0.005 AND r.estado IN ('activa', 'pendiente'))
        )
      ORDER BY COALESCE(r.hora_entrada, r.creado_en) DESC, h.numero
    ''', params: [sesionId, desde.toIso8601String(), hasta.toIso8601String()]);

    return rows.map((r) {
      return ReservaTurnoResumen(
        reservaId: (r['reserva_id'] as num?)?.toInt() ?? 0,
        fechaInicio: _parseDate(r['fecha_inicio']) ?? DateTime.now(),
        fechaFin: _parseDate(r['fecha_fin']) ?? DateTime.now(),
        horaEntrada: _parseDate(r['hora_entrada']),
        horaSalida: _parseDate(r['hora_salida']),
        estado: r['estado'] as String? ?? '',
        modalidad: r['modalidad'] as String? ?? 'noche',
        bloqueHoras: (r['bloque_horas'] as num?)?.toInt(),
        habitacionNumero: r['habitacion_numero'] as String? ?? '',
        habitacionTipo: r['habitacion_tipo'] as String? ?? '',
        huespedNombre: [
          r['huesped_nombre'] as String? ?? '',
          r['apellido'] as String?,
        ].where((s) => s != null && s.isNotEmpty).join(' '),
        creadoEn: _parseDate(r['creado_en']),
        totalCobradoTurno: (r['total_cobrado_turno'] as num?)?.toDouble() ?? 0,
        cobrosTurno: (r['cobros_turno'] as num?)?.toInt() ?? 0,
        saldoPendiente: (r['saldo_pendiente'] as num?)?.toDouble() ?? 0,
      );
    }).toList();
  }

  /// Reservas ocupadas/activas con saldo pendiente (cuenta pendiente).
  Future<List<ReservaCuentaPendiente>> reservasConCuentaPendiente() async {
    final rows = await _db.executeSql('''
      SELECT
        r.id AS reserva_id,
        r.fecha_inicio,
        r.fecha_fin,
        r.hora_entrada,
        r.estado,
        r.modalidad,
        h.numero AS habitacion_numero,
        th.nombre AS habitacion_tipo,
        hues.nombre AS huesped_nombre,
        hues.apellido,
        COALESCE(deudas.pendiente, 0) AS saldo_pendiente
      FROM hosteleria_reservas r
      JOIN habitaciones h ON h.id = r.habitacion_id
      LEFT JOIN tipos_habitacion th ON th.id = h.tipo_id
      JOIN hosteleria_huespedes hues ON hues.id = r.huesped_id
      JOIN (
        SELECT reserva_id, SUM(monto_pendiente) AS pendiente
        FROM hosteleria_cuentas
        WHERE tipo = 'deuda' AND estado = 'pendiente' AND reserva_id IS NOT NULL
        GROUP BY reserva_id
        HAVING SUM(monto_pendiente) > 0.005
      ) deudas ON deudas.reserva_id = r.id
      WHERE r.estado IN ('activa', 'pendiente')
      ORDER BY h.numero, r.fecha_inicio
    ''');
    return rows.map((r) {
      return ReservaCuentaPendiente(
        reservaId: (r['reserva_id'] as num?)?.toInt() ?? 0,
        fechaInicio: _parseDate(r['fecha_inicio']) ?? DateTime.now(),
        fechaFin: _parseDate(r['fecha_fin']) ?? DateTime.now(),
        horaEntrada: _parseDate(r['hora_entrada']),
        estado: r['estado'] as String? ?? '',
        modalidad: r['modalidad'] as String? ?? 'noche',
        habitacionNumero: r['habitacion_numero'] as String? ?? '',
        habitacionTipo: r['habitacion_tipo'] as String? ?? '',
        huespedNombre: [
          r['huesped_nombre'] as String? ?? '',
          r['apellido'] as String?,
        ].where((s) => s != null && s.isNotEmpty).join(' '),
        saldoPendiente: (r['saldo_pendiente'] as num?)?.toDouble() ?? 0,
      );
    }).toList();
  }

  /// Pagos registrados en el turno, en orden cronológico.
  Future<List<PagoTurnoResumen>> pagosDelTurno({
    required int sesionId,
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final rows = await _db.executeSql('''
      SELECT
        p.id,
        p.creado_en,
        p.metodo,
        p.monto,
        p.monto_efectivo,
        p.monto_favor,
        p.referencia,
        p.reserva_id,
        h.numero AS habitacion_numero,
        hues.nombre AS huesped_nombre,
        hues.apellido
      FROM hosteleria_pagos p
      LEFT JOIN hosteleria_reservas r ON r.id = p.reserva_id
      LEFT JOIN habitaciones h ON h.id = r.habitacion_id
      LEFT JOIN hosteleria_huespedes hues ON hues.id = p.huesped_id
      WHERE p.sesion_id = \$1
         OR (p.sesion_id IS NULL AND p.creado_en >= \$2 AND p.creado_en <= \$3)
      ORDER BY p.creado_en ASC, p.id ASC
    ''', params: [sesionId, desde.toIso8601String(), hasta.toIso8601String()]);
    return rows.map((r) {
      final metodo = r['metodo'] as String? ?? '';
      return PagoTurnoResumen(
        id: (r['id'] as num?)?.toInt() ?? 0,
        creadoEn: _parseDate(r['creado_en']),
        metodo: metodo,
        monto: (r['monto'] as num?)?.toDouble() ?? 0,
        montoEfectivo: (r['monto_efectivo'] as num?)?.toDouble() ?? 0,
        montoFavor: (r['monto_favor'] as num?)?.toDouble() ?? 0,
        // La moneda se deriva del catálogo; `hosteleria_pagos` no guarda
        // columnas `moneda` ni `monto_original`. Los métodos `_bs` son en
        // bolívares; el resto, en dólares (misma regla que `MetodoPago.esBs`).
        moneda: metodo.endsWith('_bs') ? PagoMoneda.bs : PagoMoneda.usd,
        referencia: r['referencia'] as String?,
        reservaId: (r['reserva_id'] as num?)?.toInt(),
        habitacionNumero: r['habitacion_numero'] as String?,
        huespedNombre: [
          r['huesped_nombre'] as String? ?? '',
          r['apellido'] as String?,
        ].where((s) => s != null && s.isNotEmpty).join(' ').trim(),
      );
    }).toList();
  }

  /// Libro de huéspedes con todos los datos necesarios para el INMV.
  /// Incluye acompañantes con sus datos de documento.
  Future<List<HostelReservaConDetalles>> libroHuespedes({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final rows = await _db.executeSql('''
      SELECT
        r.id AS reserva_id,
        r.fecha_inicio,
        r.fecha_fin,
        r.hora_entrada,
        r.hora_salida,
        r.entrada_anticipada,
        r.cargo_anticipada,
        r.excepcion_anticipada,
        r.estado,
        r.modalidad,
        r.bloque_horas,
        h.numero AS habitacion_numero,
        th.nombre AS habitacion_tipo,
        hues.id AS huesped_id,
        hues.nombre AS huesped_nombre,
        hues.apellido,
        hues.tipo_documento,
        hues.numero_documento,
        hues.telefono,
        hues.nacionalidad,
        hues.procedencia,
        hues.destino,
        hues.notas AS huesped_notas,
        r.notas AS reserva_notas,
        r.grupo_id,
        g.nombre AS grupo_nombre,
        COALESCE(pagos.total, 0) AS total_cobrado_turno,
        COALESCE(deudas.pendiente, 0) AS saldo_pendiente
      FROM hosteleria_reservas r
      JOIN habitaciones h ON h.id = r.habitacion_id
      LEFT JOIN tipos_habitacion th ON th.id = h.tipo_id
      JOIN hosteleria_huespedes hues ON hues.id = r.huesped_id
      LEFT JOIN hosteleria_grupos g ON g.id = r.grupo_id
      LEFT JOIN (
        SELECT reserva_id, SUM(monto) AS total
        FROM hosteleria_pagos
        WHERE sesion_id IS NOT NULL AND reserva_id IS NOT NULL
        GROUP BY reserva_id
      ) pagos ON pagos.reserva_id = r.id
      LEFT JOIN (
        SELECT reserva_id, SUM(monto_pendiente) AS pendiente
        FROM hosteleria_cuentas
        WHERE tipo = 'deuda' AND estado = 'pendiente' AND reserva_id IS NOT NULL
        GROUP BY reserva_id
      ) deudas ON deudas.reserva_id = r.id
      WHERE r.fecha_inicio <= \$2 AND r.fecha_fin >= \$1
        AND r.estado NOT IN ('cancelada')
      ORDER BY h.numero, r.fecha_inicio
    ''', params: [_fechaSql(desde), _fechaSql(hasta)]);

    final reservasIds = rows.map((r) => r['reserva_id'] as int).toSet();

    // Acompañantes de todas las reservas
    final acompanantesPorReserva = <int, List<AcompanteDetalle>>{};
    if (reservasIds.isNotEmpty) {
      final listaIds = reservasIds.toList();
      final placeholders =
          List.generate(listaIds.length, (i) => '\$${i + 1}').join(', ');

      final acompanantes = await _db.executeSql('''
        SELECT
          p.reserva_id,
          h.id AS huesped_id,
          h.nombre,
          h.apellido,
          h.tipo_documento,
          h.numero_documento
        FROM hosteleria_reserva_personas p
        JOIN hosteleria_huespedes h ON h.id = p.huesped_id
        WHERE p.rol = 'acompanante'
          AND p.reserva_id IN ($placeholders)
        ORDER BY p.reserva_id, h.nombre
      ''', params: listaIds);

      for (final a in acompanantes) {
        final rid = a['reserva_id'] as int;
        (acompanantesPorReserva[rid] ??= []).add(AcompanteDetalle(
          nombre: a['nombre'] as String? ?? '',
          apellido: a['apellido'] as String?,
          tipoDocumento: a['tipo_documento'] as String?,
          numeroDocumento: a['numero_documento'] as String?,
        ));
      }
    }

      return rows.map((r) {
      final reservaId = r['reserva_id'] as int;
      final personas =
          1 + (acompanantesPorReserva[reservaId]?.length ?? 0);
      return HostelReservaConDetalles.fromMap(r,
          acompanantes: acompanantesPorReserva[reservaId] ?? const []);
    }).toList()
      ..sort((a, b) {
        final cmpHab = (a.habitacionNumero ?? '').compareTo(b.habitacionNumero ?? '');
        if (cmpHab != 0) return cmpHab;
        final aIng = a.horaEntrada ?? a.fechaIngreso;
        final bIng = b.horaEntrada ?? b.fechaIngreso;
        return aIng.compareTo(bIng);
      });
  }

  String _fechaSql(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString())?.toLocal();
  }
}

// -------------------------------------------------------------------
// Modelos de reportes
// -------------------------------------------------------------------

class OcupacionDia {
  const OcupacionDia({
    required this.dia,
    required this.totalHabitaciones,
    required this.ocupadas,
    required this.porcentaje,
  });

  final DateTime dia;
  final int totalHabitaciones;
  final int ocupadas;
  final double porcentaje; // 0-100
}

class OcupacionSemana {
  const OcupacionSemana({
    required this.semanaInicio,
    required this.promedioOcupacion,
    required this.dias,
  });

  final DateTime semanaInicio; // lunes
  final double promedioOcupacion;
  final List<OcupacionDia> dias;
}

class OcupacionMes {
  const OcupacionMes({
    required this.ano,
    required this.mes,
    required this.promedioOcupacion,
    required this.dias,
  });

  final int ano;
  final int mes;
  final double promedioOcupacion;
  final List<OcupacionDia> dias;
}

class IngresoPorTipo {
  const IngresoPorTipo({
    required this.tipo,
    required this.estancias,
    required this.total,
  });

  final String tipo;
  final int estancias;
  final double total;
}

class IngresoPorModalidad {
  const IngresoPorModalidad({
    required this.modalidad,
    required this.estancias,
    required this.total,
  });

  final ModalidadEstancia modalidad;
  final int estancias;
  final double total;
}

class IngresoDia {
  const IngresoDia({
    required this.dia,
    required this.estancias,
    required this.total,
  });

  final DateTime dia;
  final int estancias;
  final double total;
}

class KpisPeriodo {
  const KpisPeriodo({
    required this.desde,
    required this.hasta,
    required this.totalHabitaciones,
    required this.diasPeriodo,
    required this.ocupacionPromedio,
    required this.totalEstancias,
    required this.ingresosTotales,
    required this.adr,
    required this.revpar,
    required this.ticketPromedio,
  });

  final DateTime desde;
  final DateTime hasta;
  final int totalHabitaciones;
  final int diasPeriodo;
  final double ocupacionPromedio; // %
  final int totalEstancias;
  final double ingresosTotales;
  final double adr; // Average Daily Rate
  final double revpar; // Revenue Per Available Room
  final double ticketPromedio;
}

class TopHuesped {
  const TopHuesped({
    required this.huespedId,
    required this.nombre,
    required this.estancias,
    required this.totalGasto,
  });

  final int huespedId;
  final String nombre;
  final int estancias;
  final double totalGasto;
}

class IngresoPorGrupo {
  const IngresoPorGrupo({
    required this.grupoId,
    required this.grupo,
    required this.estancias,
    required this.total,
  });

  final int grupoId;
  final String grupo;
  final int estancias;
  final double total;
}

/// Hu?sped en el reporte diario (titular de la reserva).
class HuespedDiario {
  const HuespedDiario({
    required this.reservaId,
    required this.fechaInicio,
    required this.fechaFin,
    this.horaEntrada,
    this.horaSalida,
    this.entradaAnticipada = false,
    this.cargoAnticipada = 0,
    this.excepcionAnticipada = false,
    required this.estado,
    required this.modalidad,
    this.bloqueHoras,
    required this.habitacionNumero,
    required this.habitacionTipo,
    required this.huespedId,
    required this.huespedNombre,
    this.huespedApellido,
    this.huespedTipoDocumento,
    this.huespedNumeroDocumento,
    this.huespedTelefono,
    this.huespedNacionalidad,
    this.huespedNotas,
    this.reservaNotas,
    this.grupoId,
    this.grupoNombre,
    required this.acompanantes,
    required this.vehiculos,
    this.totalCobradoTurno = 0,
    this.saldoPendiente = 0,
  });

  final int reservaId;
  final DateTime fechaInicio;
  final DateTime fechaFin;
  final DateTime? horaEntrada;

  /// Momento real en que el huésped entregó la habitación.
  final DateTime? horaSalida;
  final bool entradaAnticipada;
  final double cargoAnticipada;
  final bool excepcionAnticipada;
  final String estado;
  final String modalidad;
  final int? bloqueHoras;
  final String habitacionNumero;
  final String habitacionTipo;
  final int huespedId;
  final String huespedNombre;
  final String? huespedApellido;
  final String? huespedTipoDocumento;
  final String? huespedNumeroDocumento;
  final String? huespedTelefono;
  final String? huespedNacionalidad;
  final String? huespedNotas;
  final String? reservaNotas;
  final int? grupoId;
  final String? grupoNombre;
  final List<AcompananteReporte> acompanantes;
  final List<VehiculoReporte> vehiculos;
  final double totalCobradoTurno;
  final double saldoPendiente;

  /// Salida operativa de la estancia: 12:00 del día de `fechaFin`.
  DateTime get salidaOperativa =>
      DateTime(fechaFin.year, fechaFin.month, fechaFin.day, 12);

  String get nombreCompleto =>
      [huespedNombre, huespedApellido].where((s) => s != null && s.isNotEmpty).join(' ');

  String get documento =>
      huespedNumeroDocumento ?? huespedTipoDocumento ?? '';

  String get entradaLabel => !entradaAnticipada
      ? ''
      : excepcionAnticipada
          ? 'Anticipada (excepción)'
          : 'Anticipada';

  String get modalidadLabel =>
      modalidad == 'horas' ? 'OP ${bloqueHoras ?? 3}h' : 'Noche';

  String get estadoLabel => switch (estado) {
        'ocupada' => 'En casa',
        'finalizada' => 'Finalizada',
        'reservada' => 'Reservada',
        'cancelada' => 'Cancelada',
        _ => estado,
      };
}

/// Reserva con ingreso dado pero saldo pendiente.
class ReservaCuentaPendiente {
  const ReservaCuentaPendiente({
    required this.reservaId,
    required this.fechaInicio,
    required this.fechaFin,
    this.horaEntrada,
    required this.estado,
    required this.modalidad,
    required this.habitacionNumero,
    required this.habitacionTipo,
    required this.huespedNombre,
    required this.saldoPendiente,
  });

  final int reservaId;
  final DateTime fechaInicio;
  final DateTime fechaFin;
  final DateTime? horaEntrada;
  final String estado;
  final String modalidad;
  final String habitacionNumero;
  final String habitacionTipo;
  final String huespedNombre;
  final double saldoPendiente;
}

/// Resumen de una reserva asociada al turno (vendida/ocupada/cobrada).
class ReservaTurnoResumen {
  const ReservaTurnoResumen({
    required this.reservaId,
    required this.fechaInicio,
    required this.fechaFin,
    this.horaEntrada,
    this.horaSalida,
    required this.estado,
    required this.modalidad,
    this.bloqueHoras,
    required this.habitacionNumero,
    required this.habitacionTipo,
    required this.huespedNombre,
    this.creadoEn,
    required this.totalCobradoTurno,
    required this.cobrosTurno,
    required this.saldoPendiente,
  });

  final int reservaId;
  final DateTime fechaInicio;
  final DateTime fechaFin;
  final DateTime? horaEntrada;
  final DateTime? horaSalida;
  final String estado;
  final String modalidad;
  final int? bloqueHoras;
  final String habitacionNumero;
  final String habitacionTipo;
  final String huespedNombre;
  final DateTime? creadoEn;
  final double totalCobradoTurno;
  final int cobrosTurno;
  final double saldoPendiente;

  String get modalidadLabel =>
      modalidad == 'horas' ? 'OP ${bloqueHoras ?? 3}h' : 'Noche';

  String get estadoLabel => switch (estado) {
        'ocupada' => 'En casa',
        'finalizada' => 'Finalizada',
        'reservada' => 'Reservada',
        'cancelada' => 'Cancelada',
        _ => estado,
      };
}

/// Pago registrado en el turno (historial cronológico).
class PagoTurnoResumen {
  const PagoTurnoResumen({
    required this.id,
    this.creadoEn,
    required this.metodo,
    required this.monto,
    required this.montoEfectivo,
    required this.montoFavor,
    required this.moneda,
    this.referencia,
    this.reservaId,
    this.habitacionNumero,
    required this.huespedNombre,
  });

  final int id;
  final DateTime? creadoEn;
  final String metodo;
  final double monto;
  final double montoEfectivo;
  final double montoFavor;
  final String moneda;
  final String? referencia;
  final int? reservaId;
  final String? habitacionNumero;
  final String huespedNombre;
}

/// Acompañante en el reporte diario.
class AcompananteReporte {
  const AcompananteReporte({
    required this.huespedId,
    required this.nombre,
    this.apellido,
    this.tipoDocumento,
    this.numeroDocumento,
    this.telefono,
    this.nacionalidad,
  });

  final int huespedId;
  final String nombre;
  final String? apellido;
  final String? tipoDocumento;
  final String? numeroDocumento;
  final String? telefono;
  final String? nacionalidad;

  String get nombreCompleto =>
      [nombre, apellido].where((s) => s != null && s.isNotEmpty).join(' ');
}

/// Vehículo en el reporte diario.
class VehiculoReporte {
  const VehiculoReporte({
    required this.placa,
    this.modelo,
  });

  final String placa;
  final String? modelo;
}
