import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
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
    final item = AperturaInicialItem(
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
    expect(filasHab.first['estado'], 'ocupada');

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
}
