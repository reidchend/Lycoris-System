import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/cuenta_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';

void main() {
  Future<({SqliteDbBackend backend, HosteleriaRepository repo, int habId})>
      preparar(String prefijo) async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp(prefijo);
    final backend = SqliteDbBackend('${dir.path}/lycoris_anular.db');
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
    return (
      backend: backend,
      repo: HosteleriaRepository(backend),
      habId: habId,
    );
  }

  Future<HostelHuesped> titular(HosteleriaRepository repo, String doc) =>
      repo.saveHuesped(
        nombre: 'Ana',
        apellido: 'Pérez',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: doc,
      );

  test('anula un check-in directo sin pago y deja la habitación libre',
      () async {
    final ctx = await preparar('hostel_anular_sin_pago_');
    final huesped = await titular(ctx.repo, 'V-30000001');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
    );
    expect(reserva.estado, HostelReservaEstado.ocupada);
    expect(reserva.esCheckinDirecto, isTrue);
    expect((await ctx.repo.cuentas.resumen(huesped.id)).deuda, 25);

    await ctx.repo.anularCheckIn(reserva.id);

    expect(await ctx.repo.getReservaActivaDeHabitacion(ctx.habId), isNull);
    final canceladas = await ctx.repo.getReservas(estado: 'cancelada');
    expect(canceladas.single.id, reserva.id);
    expect(canceladas.single.horaEntrada, isNull);
    expect(canceladas.single.horaSalida, isNull);

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    expect(resumen.favor, 0);
    expect(resumen.cuentas, isEmpty);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), isEmpty);
  });

  test('anula el check-in de una reserva previa y la devuelve a reservada',
      () async {
    final ctx = await preparar('hostel_anular_reserva_previa_');
    final huesped = await titular(ctx.repo, 'V-30000009');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
    );
    expect(reserva.estado, HostelReservaEstado.reservada);
    expect(reserva.esCheckinDirecto, isFalse);

    await Future.delayed(const Duration(milliseconds: 20));
    await ctx.repo.realizarCheckIn(reserva.id);
    final checkin = await ctx.repo.getReservaActivaDeHabitacion(ctx.habId);
    expect(checkin, isNotNull);
    expect(checkin!.estado, HostelReservaEstado.ocupada);
    expect(checkin.horaEntrada, isNotNull);
    expect(checkin.esCheckinDirecto, isFalse);
    expect((await ctx.repo.cuentas.resumen(huesped.id)).deuda, greaterThan(0));

    await ctx.repo.anularCheckIn(reserva.id);

    final activa = await ctx.repo.getReservaActivaDeHabitacion(ctx.habId);
    expect(activa, isNotNull);
    expect(activa!.id, reserva.id);
    expect(activa.estado, HostelReservaEstado.reservada);
    expect(activa.horaEntrada, isNull);
    expect(activa.horaSalida, isNull);
    expect((await ctx.repo.cuentas.resumen(huesped.id)).cuentas, isEmpty);
  });

  test('anula el check-in con pago exacto y revierte el pago y el cargo',
      () async {
    final ctx = await preparar('hostel_anular_pago_exacto_');
    final huesped = await titular(ctx.repo, 'V-30000002');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 25,
      ),
    );

    var resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    expect(resumen.cuentas, hasLength(1));
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), hasLength(1));

    await ctx.repo.anularCheckIn(reserva.id);

    resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    expect(resumen.favor, 0);
    expect(resumen.cuentas, isEmpty);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), isEmpty);
    expect(await ctx.repo.getReservaActivaDeHabitacion(ctx.habId), isNull);
  });

  test('anula un check-in con pago parcial y deja la cuenta sin cargos',
      () async {
    final ctx = await preparar('hostel_anular_pago_parcial_');
    final huesped = await titular(ctx.repo, 'V-30000003');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 10,
      ),
    );

    var resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 15);
    expect(resumen.cuentas.single.saldoPendiente, 15);

    await ctx.repo.anularCheckIn(reserva.id);

    resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    expect(resumen.cuentas, isEmpty);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), isEmpty);
  });

  test('al revertir el pago del check-in restaura otras deudas que cubrió',
      () async {
    final ctx = await preparar('hostel_anular_pago_otros_cargos_');
    final huesped = await titular(ctx.repo, 'V-30000004');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
    );
    final cargoId = (await ctx.repo.cuentas.resumen(huesped.id))
        .cuentas
        .single
        .id;
    final consumoId = await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.deuda,
      monto: 10,
      descripcion: 'Consumo POS',
      reservaId: reserva.id,
    );

    await ctx.repo.cuentas.registrarPago(
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 35,
      ),
      cuentaIds: [cargoId, consumoId],
      huespedId: huesped.id,
      reservaId: reserva.id,
    );
    expect((await ctx.repo.cuentas.resumen(huesped.id)).deuda, 0);

    await ctx.repo.anularCheckIn(reserva.id);

    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.cuentas, hasLength(1));
    expect(resumen.cuentas.single.id, consumoId);
    expect(resumen.cuentas.single.descripcion, 'Consumo POS');
    expect(resumen.cuentas.single.estado, CuentaEstado.pendiente);
    expect(resumen.cuentas.single.saldoPendiente, 10);
    expect(resumen.deuda, 10);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), isEmpty);
    expect(await ctx.repo.getReservaActivaDeHabitacion(ctx.habId), isNull);
  });

  test('cancelarReserva deja la habitación libre', () async {
    final ctx = await preparar('hostel_anular_liberar_');
    final huesped = await titular(ctx.repo, 'V-30000005');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
    );

    await ctx.repo.anularCheckIn(reserva.id, cancelarReserva: true);

    expect(await ctx.repo.getReservaActivaDeHabitacion(ctx.habId), isNull);
    expect((await ctx.repo.cuentas.resumen(huesped.id)).cuentas, isEmpty);
  });

  test('anula un pago con sobrante a favor sin usar y elimina el saldo',
      () async {
    final ctx = await preparar('hostel_anular_sobrante_');
    final huesped = await titular(ctx.repo, 'V-30000008');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 30,
      ),
    );
    var resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.favor, 5);
    expect(resumen.cuentas, hasLength(2));

    await ctx.repo.anularCheckIn(reserva.id);

    resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    expect(resumen.favor, 0);
    expect(resumen.cuentas, isEmpty);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), isEmpty);
  });

  test('rechaza anular check-in si no está ocupada', () async {
    final ctx = await preparar('hostel_anular_no_ocupada_');
    final huesped = await titular(ctx.repo, 'V-30000006');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora.add(const Duration(days: 1)),
      fechaSalida: ahora.add(const Duration(days: 2)),
      titular: huesped,
      capacidadMax: 2,
    );

    await expectLater(
      ctx.repo.anularCheckIn(reserva.id),
      throwsA(isA<Exception>()),
    );
  });

  test('rechaza anular si el saldo a favor del pago ya fue consumido',
      () async {
    final ctx = await preparar('hostel_anular_favor_usado_');
    final huesped = await titular(ctx.repo, 'V-30000007');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 30,
      ),
    );
    final consumoId = await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.deuda,
      monto: 5,
      descripcion: 'Consumo POS',
      reservaId: reserva.id,
    );
    // Usa el saldo a favor generado por el pago del check-in.
    await ctx.repo.cuentas.registrarPago(
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 0,
        usarSaldoFavor: true,
      ),
      cuentaIds: [consumoId],
      huespedId: huesped.id,
      reservaId: reserva.id,
    );
    expect((await ctx.repo.cuentas.resumen(huesped.id)).favor, 0);

    await expectLater(
      ctx.repo.anularCheckIn(reserva.id),
      throwsA(isA<Exception>()),
    );

    // La transacción se revirtió: la estancia sigue ocupada y con el pago.
    final activa = await ctx.repo.getReservaActivaDeHabitacion(ctx.habId);
    expect(activa!.estado, HostelReservaEstado.ocupada);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), hasLength(2));
    expect((await ctx.repo.cuentas.resumen(huesped.id)).deuda, 0);
  });
}
