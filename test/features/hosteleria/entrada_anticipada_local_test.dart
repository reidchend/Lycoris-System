import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';

void main() {
  Future<({SqliteDbBackend backend, HosteleriaRepository repo, int habId})>
      preparar() async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_anticipada_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_anticipada.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await ensureTiposHabitacion(backend);
    await ensureMetodosPago(backend);
    final habId = await backend.insert('habitaciones', {
      'numero': '02',
      'piso': 'PB',
      'tipo': 'Matrimonial',
      'tipo_id': 2,
      'activo': 1,
      'estado': 'libre',
      'creado_en': DateTime.now().toIso8601String(),
    });
    final repo = HosteleriaRepository(backend);
    await repo.actualizarCostosTipo(2, 25, 9, costoAnticipada: 5);
    return (backend: backend, repo: repo, habId: habId);
  }

  Future<HostelHuesped> titular(HosteleriaRepository repo) =>
      repo.saveHuesped(
        nombre: 'Ana',
        apellido: 'Pérez',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: 'V-12345678',
      );

  test('llegada entre 06:00 y 12:00 cobra entrada anticipada una sola vez',
      () async {
    final ctx = await preparar();
    final huesped = await titular(ctx.repo);
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: DateTime(2026, 3, 10, 7, 30),
      fechaSalida: DateTime(2026, 3, 11),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
    );

    expect(reserva.entradaAnticipada, isTrue);
    expect(reserva.excepcionAnticipada, isFalse);
    expect(reserva.cargoAnticipada, 5);
    expect(reserva.salidaOperativa, DateTime(2026, 3, 11, 12));

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 30);
    expect(resumen.cuentas, hasLength(2));
    expect(
      resumen.cuentas.map((c) => c.descripcion),
      contains(contains('Entrada anticipada')),
    );
  });

  test('excepción conserva salida al día siguiente pero no cobra el extra',
      () async {
    final ctx = await preparar();
    final huesped = await titular(ctx.repo);
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: DateTime(2026, 3, 10, 8),
      fechaSalida: DateTime(2026, 3, 11),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      excepcionAnticipada: true,
    );

    expect(reserva.entradaAnticipada, isTrue);
    expect(reserva.excepcionAnticipada, isTrue);
    expect(reserva.cargoAnticipada, 0);
    expect(reserva.salidaOperativa, DateTime(2026, 3, 11, 12));

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 25);
    expect(resumen.cuentas, hasLength(1));
  });

  test('reserva futura no aplica anticipada y ancla la salida a las 12:00',
      () async {
    final ctx = await preparar();
    final huesped = await titular(ctx.repo);
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: DateTime(2026, 3, 10, 7),
      fechaSalida: DateTime(2026, 3, 12),
      titular: huesped,
      capacidadMax: 2,
    );

    expect(reserva.estado, HostelReservaEstado.reservada);
    expect(reserva.entradaAnticipada, isFalse);
    expect(reserva.cargoAnticipada, 0);
    expect(reserva.salidaOperativa, DateTime(2026, 3, 12, 12));

    final checkin = await ctx.repo.realizarCheckInCompleto(
      reservaId: reserva.id,
      titular: huesped,
      capacidadMax: 2,
      fechaIngreso: DateTime(2026, 3, 10, 7, 30),
      fechaSalida: DateTime(2026, 3, 12),
    );
    expect(checkin.entradaAnticipada, isTrue);
    expect(checkin.cargoAnticipada, 5);
    expect(checkin.salidaOperativa, DateTime(2026, 3, 12, 12));

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 55);
  });

  test('llegada de madrugada sale a las 12:00 del mismo día sin extra',
      () async {
    final ctx = await preparar();
    final huesped = await titular(ctx.repo);
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: DateTime(2026, 3, 10, 1),
      fechaSalida: DateTime(2026, 3, 11),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
    );

    expect(reserva.entradaAnticipada, isFalse);
    expect(reserva.cargoAnticipada, 0);
    expect(reserva.salidaOperativa, DateTime(2026, 3, 10, 12));

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 25);
    expect(resumen.cuentas, hasLength(1));
  });
}
