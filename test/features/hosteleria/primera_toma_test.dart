import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_db_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';

void main() {
  SqliteDbBackend.initFFI();

  Future<({SqliteDbBackend backend, HosteleriaRepository repo})>
      preparar() async {
    final dir = await Directory.systemTemp.createTemp('lycoris_primera_toma');
    final backend = SqliteDbBackend('${dir.path}/primera_toma.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    // Una habitación de prueba.
    await backend.insert('habitaciones', {
      'numero': '101',
      'piso': '1',
      'tipo': 'Doble',
      'activo': 1,
      'estado': EstadoHabitacion.libre,
      'creado_en': '2026-01-01',
      'updated_at': '2026-01-01',
    });
    return (
      backend: backend,
      repo: HosteleriaRepository(backend),
    );
  }

  test('primera toma guarda estado, nombre de referencia y saldo deudor',
      () async {
    final ctx = await preparar();
    const item = AperturaInicialItem(
      habitacionId: 1,
      numero: '101',
      tipo: 'Doble',
      estadoActual: EstadoHabitacion.libre,
      estadoOperativo: 'ocupada',
      huespedReferencia: 'Juan Pérez',
      tipoSaldo: TipoSaldoApertura.deuda,
      montoSaldo: 50,
    );

    await ctx.repo.guardarAperturaInicial([item], 1);

    final aperturas = await ctx.repo.getAperturaInicial();
    expect(aperturas.length, 1);
    final a = aperturas.first;
    expect(a.estadoOperativo, 'ocupada');
    expect(a.huespedReferencia, 'Juan Pérez');
    expect(a.tipoSaldo, TipoSaldoApertura.deuda);
    expect(a.montoSaldo, 50);

    // La habitación pasó a ocupada.
    final filasHab = await ctx.backend.executeSql(
      'SELECT estado FROM habitaciones WHERE id = 1',
    );
    expect(filasHab.first['estado'], EstadoHabitacion.libre);

    // Se creó una reserva ocupada para la habitación (el nombre real solo
    // queda como referencia en hosteleria_apertura_inicial, no en huéspedes).
    final reservas = await ctx.backend.executeSql(
      'SELECT estado FROM hosteleria_reservas WHERE habitacion_id = 1',
    );
    expect(reservas.first['estado'], 'ocupada');

    // Se creó una cuenta de deuda pendiente.
    final cuentas = await ctx.backend.executeSql(
      "SELECT tipo, monto_pendiente, estado FROM hosteleria_cuentas "
      'WHERE descripcion = ?',
      params: ['Primera toma del sistema'],
    );
    expect(cuentas.length, 1);
    expect(cuentas.first['tipo'], 'deuda');
    expect(cuentas.first['monto_pendiente'], 50);
    expect(cuentas.first['estado'], 'pendiente');
  });

  test('guarda y recupera primera toma sin la tabla de apertura (PostgreSQL)',
      () async {
    final ctx = await preparar();
    final backend = _SinTablaAperturaBackend(ctx.backend);
    final repo = HosteleriaRepository(backend);
    final item = AperturaInicialItem(
      habitacionId: 1,
      numero: '101',
      tipo: 'Doble',
      estadoActual: EstadoHabitacion.libre,
      estadoOperativo: 'ocupada',
      huespedReferencia: 'Ana López',
      tipoSaldo: TipoSaldoApertura.favor,
      montoSaldo: 25,
      fechaEntrada: DateTime(2026, 12, 26),
      fechaSalida: DateTime(2026, 12, 28),
    );

    await repo.guardarAperturaInicial([item], 1);

    final filasHab = await ctx.backend.executeSql(
      'SELECT estado FROM habitaciones WHERE id = 1',
    );
    expect(filasHab.first['estado'], EstadoHabitacion.libre);

    final reservas = await ctx.backend.executeSql(
      "SELECT estado, notas, fecha_inicio FROM hosteleria_reservas "
      'WHERE habitacion_id = 1',
    );
    expect(reservas.first['estado'], 'ocupada');
    expect(reservas.first['notas'], contains('Ana López'));
    expect(reservas.first['fecha_inicio'], '2026-12-26');

    final cuentas = await ctx.backend.executeSql(
      "SELECT tipo, monto_pendiente FROM hosteleria_cuentas "
      "WHERE descripcion = 'Primera toma del sistema'",
    );
    expect(cuentas.length, 1);
    expect(cuentas.first['tipo'], 'favor');
    expect(cuentas.first['monto_pendiente'], 25);

    final recargado = await repo.getAperturaInicial();
    expect(recargado.length, 1);
    expect(recargado.first.estadoOperativo, 'ocupada');
    expect(recargado.first.huespedReferencia, 'Ana López');
    expect(recargado.first.tipoSaldo, TipoSaldoApertura.favor);
    expect(recargado.first.montoSaldo, 25);
    expect(recargado.first.fechaEntrada, DateTime(2026, 12, 26));
    expect(recargado.first.fechaSalida, DateTime(2026, 12, 28));
  });
}

class _SinTablaAperturaBackend implements HostelDbBackend {
  _SinTablaAperturaBackend(this._inner);

  final HostelDbBackend _inner;

  @override
  Future<List<Map<String, dynamic>>> executeSql(
    String sql, {
    List<dynamic> params = const [],
  }) async {
    if (sql.contains('to_regclass')) return [];
    if (sql.contains('hosteleria_apertura_inicial')) {
      throw StateError('relation "hosteleria_apertura_inicial" does not exist');
    }
    return _inner.executeSql(sql, params: params);
  }

  @override
  Future<int> executeCommand(
    String sql, {
    List<dynamic> params = const [],
  }) =>
      _inner.executeCommand(sql, params: params);

  @override
  Future<int> insert(String table, Map<String, dynamic> data) =>
      _inner.insert(table, data);

  @override
  Future<void> updateById(
    String table,
    int id,
    Map<String, dynamic> data,
  ) =>
      _inner.updateById(table, id, data);

  @override
  Future<void> deleteById(String table, int id) =>
      _inner.deleteById(table, id);

  @override
  Future<Map<String, dynamic>?> fetchById(String table, int id) =>
      _inner.fetchById(table, id);

  @override
  Future<List<Map<String, dynamic>>> fetchAll(
    String table, {
    String? orderBy,
    bool ascending = true,
    int? limit,
    Map<String, dynamic>? filters,
    String? search,
    String? searchColumn,
  }) =>
      _inner.fetchAll(
        table,
        orderBy: orderBy,
        ascending: ascending,
        limit: limit,
        filters: filters,
        search: search,
        searchColumn: searchColumn,
      );

  @override
  Future<T> transaction<T>(Future<T> Function(HostelDbBackend tx) action) =>
      _inner.transaction((tx) => action(_SinTablaAperturaBackend(tx)));
}
