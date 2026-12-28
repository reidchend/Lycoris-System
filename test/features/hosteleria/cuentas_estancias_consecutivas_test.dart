import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/cuenta_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';

/// Reproduce el reporte: dos estancias (check-in / check-out) el mismo día en
/// la misma habitación, y verifica si los saldos a favor se mezclan entre
/// titulares o entre estancias del mismo titular.
void main() {
  Future<({SqliteDbBackend backend, HosteleriaRepository repo, int habId})>
      preparar() async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('cuentas_estancias_');
    final backend = SqliteDbBackend('${dir.path}/lycoris.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await ensureTiposHabitacion(backend);
    await ensureMetodosPago(backend);
    final habId = await backend.insert('habitaciones', {
      'numero': '35',
      'piso': '1',
      'tipo': 'Matrimonial',
      'tipo_id': 2,
      'activo': 1,
      'estado': 'libre',
      'creado_en': DateTime.now().toIso8601String(),
    });
    return (
      backend: backend,
      repo: HosteleriaRepository(backend),
      habId: habId
    );
  }

  Future<HostelHuesped> titular(HosteleriaRepository repo, String doc,
      {String nombre = 'Daniel'}) => repo.saveHuesped(
        nombre: nombre,
        apellido: 'Pérez',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: doc,
      );

  const pagoExacto = PagoCheckin(
    metodo: MetodoPago.efectivo,
    montoRecibido: 25,
  );
  const pagoConFavor = PagoCheckin(
    metodo: MetodoPago.efectivo,
    montoRecibido: 75, // deuda de $25 + $50 de sobrante a favor
  );
  const consumirFavor = PagoCheckin(
    metodo: MetodoPago.efectivo,
    montoRecibido: 0,
    usarSaldoFavor: true,
  );

  test(
      'mismo titular en dos estancias del mismo día: el panel por cliente mezcla los saldos (BUG)',
      () async {
    final ctx = await preparar();
    final daniel = await titular(ctx.repo, 'V-11111111');
    final base = DateTime(2026, 12, 27, 14, 0);

    // Estancia A: Daniel entra a las 14:00, paga exacto ($25), se retira el
    // mismo día. Cuenta cerrada en $0.
    final reservaA = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: base,
      fechaSalida: base.add(const Duration(days: 1)),
      titular: daniel,
      capacidadMax: 2,
      ocupar: true,
      pago: pagoExacto,
    );
    await ctx.repo.realizarCheckOut(reservaA.id, habitacionId: ctx.habId);

    // Estancia B: mismo titular (Daniel), misma habitación 35, mismo día por
    // la noche. Paga $75: $25 de la habitación y $50 quedan como saldo a favor.
    final reservaB = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: base.add(const Duration(hours: 6)),
      fechaSalida: base.add(const Duration(days: 1, hours: 6)),
      titular: daniel,
      capacidadMax: 2,
      ocupar: true,
      pago: pagoConFavor,
    );

    // --- Comportamiento actual (erróneo según el reporte) ---
    // El resumen por cliente (huesped_id) mezcla las dos estancias: Daniel
    // aparece con el saldo a favor de la Estancia B ($50) aunque su Estancia A
    // ya está cerrada en $0.
    final resumenDaniel = await ctx.repo.cuentas.resumen(daniel.id);
    expect(resumenDaniel.favor, equals(50.0));
    expect(resumenDaniel.deuda, equals(0.0));

    // Cada estancia aislada por reserva_id SÍ separa los saldos.
    final resumenA =
        await ctx.repo.cuentas.resumenPorReserva(reservaA.id, daniel.id);
    expect(resumenA.favor, equals(0.0));
    expect(resumenA.deuda, equals(0.0));

    final resumenB =
        await ctx.repo.cuentas.resumenPorReserva(reservaB.id, daniel.id);
    expect(resumenB.favor, equals(50.0));
    expect(resumenB.deuda, equals(0.0));

    // Renovación de la Estancia B: se consume el saldo a favor de $50 para
    // pagar la deuda de renovación ($25). Deben quedar $25 a favor de Daniel.
    final renovacion = await ctx.repo.renovarEstancia(
      reservaId: reservaB.id,
      noches: 1,
      pago: consumirFavor,
    );
    expect(renovacion.cuentaId, isNotNull);

    final despues = await ctx.repo.cuentas.resumen(daniel.id);
    expect(despues.favor, equals(25.0));
    expect(despues.deuda, equals(0.0));

    // El historial de pagos de Daniel solo debe contener sus propios pagos.
    final pagosDaniel = await ctx.repo.cuentas.historialPagos(daniel.id);
    expect(
      pagosDaniel.every((p) => p.huespedId == daniel.id),
      isTrue,
    );
  });

  test(
      'titulares distintos en dos estancias del mismo día: no hay mezclado de saldos',
      () async {
    final ctx = await preparar();
    final daniel = await titular(ctx.repo, 'V-22222222', nombre: 'Daniel');
    final carlos = await titular(ctx.repo, 'V-33333333', nombre: 'Carlos');
    final base = DateTime(2026, 12, 27, 14, 0);

    // Estancia A: Daniel, paga exacto, check-out -> $0.
    final reservaA = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: base,
      fechaSalida: base.add(const Duration(days: 1)),
      titular: daniel,
      capacidadMax: 2,
      ocupar: true,
      pago: pagoExacto,
    );
    await ctx.repo.realizarCheckOut(reservaA.id, habitacionId: ctx.habId);

    // Estancia B: Carlos (titular distinto), misma habitación, mismo día.
    // Paga $75 -> $50 a favor bajo Carlos.
    final reservaB = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: base.add(const Duration(hours: 6)),
      fechaSalida: base.add(const Duration(days: 1, hours: 6)),
      titular: carlos,
      capacidadMax: 2,
      ocupar: true,
      pago: pagoConFavor,
    );

    // Daniel NO debe aparecer con el saldo a favor de Carlos.
    final resumenDaniel = await ctx.repo.cuentas.resumen(daniel.id);
    expect(resumenDaniel.favor, equals(0.0));
    expect(resumenDaniel.deuda, equals(0.0));

    final resumenCarlos = await ctx.repo.cuentas.resumen(carlos.id);
    expect(resumenCarlos.favor, equals(50.0));
    expect(resumenCarlos.deuda, equals(0.0));

    // Cada estancia aislada por reserva_id.
    expect(
      (await ctx.repo.cuentas.resumenPorReserva(reservaA.id, daniel.id)).favor,
      equals(0.0),
    );
    expect(
      (await ctx.repo.cuentas.resumenPorReserva(reservaB.id, carlos.id)).favor,
      equals(50.0),
    );

    // Los pagos no se mezclan entre titulares.
    final pagosDaniel = await ctx.repo.cuentas.historialPagos(daniel.id);
    expect(
      pagosDaniel.every((p) => p.huespedId == daniel.id),
      isTrue,
    );
    final pagosCarlos = await ctx.repo.cuentas.historialPagos(carlos.id);
    expect(
      pagosCarlos.every((p) => p.huespedId == carlos.id),
      isTrue,
    );
  });
}
