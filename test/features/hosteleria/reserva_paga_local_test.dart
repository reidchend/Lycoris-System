import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/cuenta_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_cuentas_pagos.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_turno_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_turnos_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';

void main() {
  Future<
      ({
        SqliteDbBackend backend,
        HosteleriaRepository repo,
        int habId,
        int hab2Id,
      })> preparar(String prefijo) async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp(prefijo);
    final backend = SqliteDbBackend('${dir.path}/lycoris_reserva_paga.db');
    await backend.open();
    addTearDown(() async {
      HostelTurnoSesion.limpiar();
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await ensureTiposHabitacion(backend);
    await ensureMetodosPago(backend);
    Future<int> insertarHab(String numero) => backend.insert('habitaciones', {
          'numero': numero,
          'piso': 'PB',
          'tipo': 'Matrimonial',
          'tipo_id': 2,
          'activo': 1,
          'estado': 'libre',
          'creado_en': DateTime.now().toIso8601String(),
        });
    final habId = await insertarHab('02');
    final hab2Id = await insertarHab('03');
    return (
      backend: backend,
      repo: HosteleriaRepository(backend),
      habId: habId,
      hab2Id: hab2Id,
    );
  }

  Future<HostelHuesped> titular(HosteleriaRepository repo, String doc) =>
      repo.saveHuesped(
        nombre: 'Ana',
        apellido: 'Pérez',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: doc,
      );

  const pagoEfectivo25 = PagoCheckin(
    metodo: MetodoPago.efectivo,
    montoRecibido: 25,
  );

  Future<HostelReserva?> buscarReserva(
      HosteleriaRepository repo, int id) async {
    final todas = await repo.getReservas();
    for (final r in todas) {
      if (r.id == id) return r;
    }
    return null;
  }

  test(
      'reserva paga total con colchón entra en turno y al ingresar no cobra ni duplica',
      () async {
    final ctx = await preparar('hostel_rp_total_');
    final huesped = await titular(ctx.repo, 'V-40000001');
    final turnos = HostelTurnosRepository(ctx.backend);
    final uId = await ctx.backend.insert('hosteleria_usuarios', {
      'nombre': 'Cajera',
      'activo': 1,
      'creado_en': DateTime.now().toIso8601String(),
    });
    final sesionId = await turnos.abrirTurno(uId, cajaInicial: 50);
    HostelTurnoSesion.activar(sesion: sesionId, usuario: uId);

    final inicio = DateTime.now().add(const Duration(days: 2));
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: DateTime(inicio.year, inicio.month, inicio.day, 14),
      fechaSalida: DateTime(inicio.year, inicio.month, inicio.day + 1, 12),
      titular: huesped,
      capacidadMax: 2,
      colchonAdicional: true,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 35),
    );

    expect(reserva.estado, HostelReservaEstado.reservada);
    expect(reserva.colchonAdicional, isTrue);

    final resumen =
        await ctx.repo.cuentas.resumenPorReserva(reserva.id, huesped.id);
    expect(resumen.deuda, 0);
    final cargo = resumen.cuentas.singleWhere((c) => c.esDeuda);
    expect(cargo.montoOriginal, 35);
    expect(cargo.montoPendiente, 0);
    expect(cargo.pendiente, isFalse);

    final pagosDb = await ctx.backend.executeSql(
      'SELECT * FROM hosteleria_pagos WHERE reserva_id = \$1',
      params: [reserva.id],
    );
    expect(pagosDb, hasLength(1));
    expect(pagosDb.single['notas'], startsWith(notaOrigenAnticipoReserva));
    expect(pagosDb.single['sesion_id'], sesionId);
    expect(pagosDb.single['usuario_id'], uId);

    final estadoPagos = await ctx.repo.cuentas.estadoPagoReservas();
    expect(estadoPagos[reserva.id]?.pagada, isTrue);
    expect(estadoPagos[reserva.id]?.pagado, 35);
    expect(estadoPagos[reserva.id]?.pendiente, 0);
    final info = await ctx.repo.cuentas.infoPagoReserva(reserva.id);
    expect(info.pagada, isTrue);

    // Al ingresar con el monto sugerido (35) no cobra de nuevo ni genera favor.
    await ctx.repo.realizarCheckInCompleto(
      reservaId: reserva.id,
      titular: huesped,
      capacidadMax: 2,
      colchonAdicional: true,
      entradaAnticipada: false,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 35),
    );

    final deudas = (await ctx.repo.cuentas.listar(huespedId: huesped.id))
        .where((c) => c.esDeuda)
        .toList();
    expect(deudas, hasLength(1));
    expect(deudas.single.saldoPendiente, 0);
    expect((await ctx.repo.cuentas.resumen(huesped.id)).deuda, 0);
    expect((await ctx.repo.cuentas.resumen(huesped.id)).favor, 0);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), hasLength(1));
  });

  test(
      'abono parcial cobra la diferencia al ingresar y al anular conserva el anticipo',
      () async {
    final ctx = await preparar('hostel_rp_abono_');
    final huesped = await titular(ctx.repo, 'V-40000002');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora.add(const Duration(days: 1)),
      fechaSalida: ahora.add(const Duration(days: 2)),
      titular: huesped,
      capacidadMax: 2,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 10),
    );

    var info = await ctx.repo.cuentas.infoPagoReserva(reserva.id);
    expect(info.pagada, isFalse);
    expect(info.pagado, 10);
    expect(info.pendiente, 15);
    // Con abono pendiente la deuda de la reserva queda visible (amarillo).
    expect((await ctx.repo.cuentas.deudaPendientePorReserva())[reserva.id], 15);

    await ctx.repo.realizarCheckInCompleto(
      reservaId: reserva.id,
      titular: huesped,
      capacidadMax: 2,
      entradaAnticipada: false,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 15),
    );

    expect((await ctx.repo.cuentas.resumen(huesped.id)).deuda, 0);
    var pagos = await ctx.repo.cuentas.historialPagos(huesped.id);
    expect(pagos, hasLength(2));
    expect(pagos.fold<double>(0, (s, p) => s + p.montoEfectivo), 25);
    info = await ctx.repo.cuentas.infoPagoReserva(reserva.id);
    expect(info.pagada, isTrue);

    // Anular el check-in devuelve a reservada, revierte solo los $15 del
    // check-in y conserva el anticipo de $10.
    await ctx.repo.anularCheckIn(reserva.id);

    final actual = await buscarReserva(ctx.repo, reserva.id);
    expect(actual?.estado, HostelReservaEstado.reservada);
    info = await ctx.repo.cuentas.infoPagoReserva(reserva.id);
    expect(info.pagado, 10);
    expect(info.pendiente, 15);
    expect(info.pagada, isFalse);
    pagos = await ctx.repo.cuentas.historialPagos(huesped.id);
    expect(pagos, hasLength(1));
    expect(pagos.single.monto, 10);
    expect(pagos.single.notas, startsWith(notaOrigenAnticipoReserva));

    // Y puede volver a hacer check-in cobrando solo los $15 restantes.
    await ctx.repo.realizarCheckIn(reserva.id,
        pago: const PagoCheckin(
          metodo: MetodoPago.efectivo,
          montoRecibido: 15,
        ));
    expect((await ctx.repo.cuentas.infoPagoReserva(reserva.id)).pagada, isTrue);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), hasLength(2));
  });

  test('exceso al prepagar queda como saldo a favor de la reserva', () async {
    final ctx = await preparar('hostel_rp_exceso_');
    final huesped = await titular(ctx.repo, 'V-40000003');
    final ahora = DateTime.now();
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora.add(const Duration(days: 1)),
      fechaSalida: ahora.add(const Duration(days: 2)),
      titular: huesped,
      capacidadMax: 2,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 40),
    );

    final info = await ctx.repo.cuentas.infoPagoReserva(reserva.id);
    expect(info.pagada, isTrue);
    expect(info.pagado, 25);
    expect(info.pendiente, 0);
    final resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    expect(resumen.favor, 15);
  });

  test('prepago multi-método USD + Bs con tasa y cobro total con saldo a favor',
      () async {
    final ctx = await preparar('hostel_rp_multimoneda_');
    final h1 = await titular(ctx.repo, 'V-40000004');
    final h2 = await titular(ctx.repo, 'V-40000005');
    final ahora = DateTime.now();

    // Multi-método: $10 USD + Bs equivalentes a $15.
    final r1 = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora.add(const Duration(days: 1)),
      fechaSalida: ahora.add(const Duration(days: 2)),
      titular: h1,
      capacidadMax: 2,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 25,
        sesionId: 77,
        usuarioId: 88,
        lineas: [
          LineaPago(
            metodo: MetodoPago.efectivo,
            montoUsd: 10,
            montoOriginal: 10,
            moneda: PagoMoneda.usd,
          ),
          LineaPago(
            metodo: MetodoPago.pagoMovilBs,
            montoUsd: 15,
            montoOriginal: 600,
            moneda: PagoMoneda.bs,
            tasa: 40,
            datos: {MetodoPagoRequisito.referencia: 'ABC99'},
          ),
        ],
      ),
    );
    expect((await ctx.repo.cuentas.infoPagoReserva(r1.id)).pagada, isTrue);
    final pagos1 = await ctx.repo.cuentas.historialPagos(h1.id);
    expect(pagos1, hasLength(2));
    for (final p in pagos1) {
      expect(p.notas, startsWith(notaOrigenAnticipoReserva));
    }
    final filasTurno = await ctx.backend.executeSql(
      'SELECT sesion_id, usuario_id FROM hosteleria_pagos WHERE reserva_id = \$1',
      params: [r1.id],
    );
    for (final f in filasTurno) {
      expect(f['sesion_id'], 77);
      expect(f['usuario_id'], 88);
    }

    // 100% cubierto con saldo a favor existente ($30 -> usa $25 y quedan $5).
    await ctx.repo.cuentas.agregar(
      huespedId: h2.id,
      tipo: CuentaTipo.favor,
      monto: 30,
      descripcion: 'Crédito previo',
    );
    final r2 = await ctx.repo.crearEstancia(
      habitacionId: ctx.hab2Id,
      fechaIngreso: ahora.add(const Duration(days: 1)),
      fechaSalida: ahora.add(const Duration(days: 2)),
      titular: h2,
      capacidadMax: 2,
      pago: const PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 0,
        usarSaldoFavor: true,
      ),
    );
    expect((await ctx.repo.cuentas.infoPagoReserva(r2.id)).pagada, isTrue);
    final resumen2 = await ctx.repo.cuentas.resumen(h2.id);
    expect(resumen2.deuda, 0);
    expect(resumen2.favor, 5);
    final pagos2 = await ctx.repo.cuentas.historialPagos(h2.id);
    expect(pagos2, hasLength(1));
    expect(pagos2.single.montoFavor, 25);
    expect(pagos2.single.notas, startsWith(notaOrigenAnticipoReserva));
  });

  test(
      'no toca deudas viejas al prepagar ni roba deudas de otra reserva futura al ingresar',
      () async {
    final ctx = await preparar('hostel_rp_traslados_');
    final huesped = await titular(ctx.repo, 'V-40000006');
    final ahora = DateTime.now();

    // Deuda vieja sin reserva y abono parcial en OTRA reserva futura.
    await ctx.repo.cuentas.agregar(
      huespedId: huesped.id,
      tipo: CuentaTipo.deuda,
      monto: 20,
      descripcion: 'Lavandería',
    );
    final otraReserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.hab2Id,
      fechaIngreso: ahora.add(const Duration(days: 3)),
      fechaSalida: ahora.add(const Duration(days: 4)),
      titular: huesped,
      capacidadMax: 2,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 10),
    );

    final reservaA = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora.add(const Duration(days: 1)),
      fechaSalida: ahora.add(const Duration(days: 2)),
      titular: huesped,
      capacidadMax: 2,
      pago: pagoEfectivo25,
    );

    // Al prepagar no se tocó ni la deuda vieja ni la otra reserva.
    final deudasTrasPrepago =
        await ctx.repo.cuentas.listar(huespedId: huesped.id);
    expect(
      deudasTrasPrepago.where(
          (c) => c.reservaId == otraReserva.id && c.saldoPendiente == 15),
      hasLength(1),
    );
    expect(
      deudasTrasPrepago
          .any((c) => c.descripcion == 'Lavandería' && c.saldoPendiente == 20),
      isTrue,
    );

    // Check-in de la reserva A sin pago adicional.
    await ctx.repo.realizarCheckInCompleto(
      reservaId: reservaA.id,
      titular: huesped,
      capacidadMax: 2,
      entradaAnticipada: false,
    );

    // La otra reserva sigue con su deuda de $15 en su propia reserva_id.
    final deudasOtra = (await ctx.repo.cuentas.listar(
      huespedId: huesped.id,
      reservaId: otraReserva.id,
    ))
        .where((c) => c.esDeuda && c.saldoPendiente > 0.005)
        .toList();
    expect(deudasOtra, hasLength(1));
    expect(deudasOtra.single.saldoPendiente, 15);
    expect(deudasOtra.single.descripcion, isNot(startsWith('Pendiente de ')));

    // Y la deuda sin reserva (Lavandería) sí se trasladó como antes.
    final cuentasA = await ctx.repo.cuentas.listar(reservaId: reservaA.id);
    expect(
      cuentasA.any((c) =>
          c.descripcion.startsWith('Pendiente de ') &&
          c.descripcion.contains('Lavandería')),
      isTrue,
    );
  });

  test(
      'concilia noches extra, colchón quitado (con ajuste a favor) y entrada anticipada',
      () async {
    final ctx = await preparar('hostel_rp_ajustes_');
    final huesped = await titular(ctx.repo, 'V-40000007');
    final ahora = DateTime.now();

    // 1) Noches extra: prepagó 1 noche ($25) y al ingresar se queda 2 ($50).
    final base14 = DateTime(ahora.year, ahora.month, ahora.day, 14);
    final rNoches = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: base14,
      fechaSalida: base14.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      pago: pagoEfectivo25,
    );
    await ctx.repo.realizarCheckInCompleto(
      reservaId: rNoches.id,
      titular: huesped,
      capacidadMax: 2,
      fechaIngreso: base14,
      fechaSalida: base14.add(const Duration(days: 2)),
      entradaAnticipada: false,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 25),
    );
    final cargosNoches = (await ctx.repo.cuentas.listar(
      huespedId: huesped.id,
      reservaId: rNoches.id,
    ))
        .where((c) => c.esDeuda && c.descripcion.startsWith('Habitación '))
        .toList();
    expect(cargosNoches, hasLength(1));
    expect(cargosNoches.single.montoOriginal, 50);
    expect(cargosNoches.single.saldoPendiente, 0);

    // 2) Colchón quitado al ingresar: prepagó 35, costo real 25 -> $10 a favor.
    final h2 = await titular(ctx.repo, 'V-40000008');
    final rColchon = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora.add(const Duration(days: 5)),
      fechaSalida: ahora.add(const Duration(days: 6)),
      titular: h2,
      capacidadMax: 2,
      colchonAdicional: true,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 35),
    );
    await ctx.repo.realizarCheckInCompleto(
      reservaId: rColchon.id,
      titular: h2,
      capacidadMax: 2,
      entradaAnticipada: false,
      colchonAdicional: false,
    );
    var infoColchon = await ctx.repo.cuentas.infoPagoReserva(rColchon.id);
    expect(infoColchon.pagada, isTrue);
    expect((await ctx.repo.cuentas.resumen(h2.id)).favor, 10);

    // Repetir no duplica el favor de ajuste.
    await ctx.repo.realizarCheckInCompleto(
      reservaId: rColchon.id,
      titular: h2,
      capacidadMax: 2,
      entradaAnticipada: false,
      colchonAdicional: false,
    );
    expect((await ctx.repo.cuentas.resumen(h2.id)).favor, 10);

    // 3) Entrada anticipada conciliada (aparece y luego se quita).
    final h3 = await titular(ctx.repo, 'V-40000009');
    final rAnt = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora.add(const Duration(days: 8)),
      fechaSalida: ahora.add(const Duration(days: 9)),
      titular: h3,
      capacidadMax: 2,
      pago: pagoEfectivo25,
    );
    await ctx.backend.transaction((tx) async {
      await ctx.repo.cuentas.registrarCobroCheckIn(
        tx: tx,
        reservaId: rAnt.id,
        huespedId: h3.id,
        habitacionId: ctx.habId,
        modalidad: ModalidadEstancia.noche,
        cargoAnticipada: 15,
        pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 15),
      );
    });
    var cuentasAnt = await ctx.repo.cuentas.listar(
      huespedId: h3.id,
      reservaId: rAnt.id,
    );
    expect(
      cuentasAnt.any((c) =>
          c.descripcion.startsWith('Entrada anticipada') &&
          c.saldoPendiente == 0),
      isTrue,
    );
    expect((await ctx.repo.cuentas.resumen(h3.id)).deuda, 0);

    await ctx.backend.transaction((tx) async {
      await ctx.repo.cuentas.registrarCobroCheckIn(
        tx: tx,
        reservaId: rAnt.id,
        huespedId: h3.id,
        habitacionId: ctx.habId,
        modalidad: ModalidadEstancia.noche,
        cargoAnticipada: 0,
      );
    });
    cuentasAnt = await ctx.repo.cuentas.listar(
      huespedId: h3.id,
      reservaId: rAnt.id,
    );
    // La entrada anticipada ya pagada ($15 en caja) se conserva saldada por
    // auditoría (no se borra un cargo con aplicaciones de pago).
    final antPagada = cuentasAnt
        .where((c) => c.descripcion.startsWith('Entrada anticipada'))
        .toList();
    expect(antPagada, hasLength(1));
    expect(antPagada.single.saldoPendiente, 0);
    expect(antPagada.single.montoOriginal, 15);
    expect((await ctx.repo.cuentas.resumen(h3.id)).deuda, 0);

    // En cambio, una entrada anticipada NO pagada sí se elimina si ya no aplica.
    final h4 = await titular(ctx.repo, 'V-40000011');
    final rAnt2 = await ctx.repo.crearEstancia(
      habitacionId: ctx.hab2Id,
      fechaIngreso: ahora.add(const Duration(days: 10)),
      fechaSalida: ahora.add(const Duration(days: 11)),
      titular: h4,
      capacidadMax: 2,
    );
    await ctx.backend.transaction((tx) async {
      await ctx.repo.cuentas.registrarCobroCheckIn(
        tx: tx,
        reservaId: rAnt2.id,
        huespedId: h4.id,
        habitacionId: ctx.hab2Id,
        modalidad: ModalidadEstancia.noche,
        cargoAnticipada: 15,
      );
    });
    await ctx.backend.transaction((tx) async {
      await ctx.repo.cuentas.registrarCobroCheckIn(
        tx: tx,
        reservaId: rAnt2.id,
        huespedId: h4.id,
        habitacionId: ctx.hab2Id,
        modalidad: ModalidadEstancia.noche,
        cargoAnticipada: 0,
      );
    });
    final cuentasAnt2 = await ctx.repo.cuentas.listar(
      huespedId: h4.id,
      reservaId: rAnt2.id,
    );
    expect(
        cuentasAnt2.any((c) => c.descripcion.startsWith('Entrada anticipada')),
        isFalse);
    // Solo queda la habitación ($25), que nunca se había pagado; ya no están los $15.
    expect((await ctx.repo.cuentas.resumen(h4.id)).deuda, 25);
  });

  test(
      'cancelar reserva y anular check-in cancelando conservan el dinero de anticipos',
      () async {
    final ctx = await preparar('hostel_rp_cancel_');
    final huesped = await titular(ctx.repo, 'V-40000010');
    final ahora = DateTime.now();

    // cancelarReserva directo sobre una reserva con abono parcial + favor.
    final r1 = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora.add(const Duration(days: 1)),
      fechaSalida: ahora.add(const Duration(days: 2)),
      titular: huesped,
      capacidadMax: 2,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 40),
    );
    await ctx.repo.cancelarReserva(r1.id);
    expect((await buscarReserva(ctx.repo, r1.id))?.estado,
        HostelReservaEstado.cancelada);
    var resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    // $15 de exceso a favor siguen disponibles para el cliente.
    expect(resumen.favor, 15);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), hasLength(1));
    expect(
        (await ctx.repo.cuentas.deudaPendientePorReserva()).containsKey(r1.id),
        isFalse);

    // anularCheckIn(cancelarReserva: true) tras check-in con abono previo.
    final r2 = await ctx.repo.crearEstancia(
      habitacionId: ctx.hab2Id,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: huesped,
      capacidadMax: 2,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 10),
    );
    await ctx.repo.realizarCheckInCompleto(
      reservaId: r2.id,
      titular: huesped,
      capacidadMax: 2,
      entradaAnticipada: false,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 15),
    );
    await ctx.repo.anularCheckIn(r2.id, cancelarReserva: true);
    expect((await buscarReserva(ctx.repo, r2.id))?.estado,
        HostelReservaEstado.cancelada);
    resumen = await ctx.repo.cuentas.resumen(huesped.id);
    expect(resumen.deuda, 0);
    final pagosR2 = (await ctx.repo.cuentas.historialPagos(huesped.id))
        .where((p) => p.reservaId == r2.id)
        .toList();
    expect(pagosR2, hasLength(1));
    expect(pagosR2.single.monto, 10);
  });

  test(
      'registrarAbonoReserva crea el cargo si faltaba y los pagos hechos en estado reservada son anticipos',
      () async {
    final ctx = await preparar('hostel_rp_abono_post_');
    final huesped = await titular(ctx.repo, 'V-40000012');
    final ahora = DateTime.now();

    // Reserva creada SIN pago (sin cargo de habitación).
    final r = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: ahora.add(const Duration(days: 1)),
      fechaSalida: ahora.add(const Duration(days: 2)),
      titular: huesped,
      capacidadMax: 2,
    );
    expect((await ctx.repo.cuentas.infoPagoReserva(r.id)).tieneCargo, isFalse);

    // Primer abono desde el detalle: $10 de $25.
    await ctx.repo.registrarAbonoReserva(
      r.id,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 10),
    );
    var info = await ctx.repo.cuentas.infoPagoReserva(r.id);
    expect(info.pagado, 10);
    expect(info.pendiente, 15);
    expect(info.pagada, isFalse);

    // Segundo abono simulando `showPagarCuentasDialog` (sin `reservaId`, solo
    // `cuentaIds`): debe detectar la reserva `reservada` y marcarlo anticipo.
    final pendientes = (await ctx.repo.cuentas.listar(
      huespedId: huesped.id,
      reservaId: r.id,
    ))
        .where((c) => c.esDeuda && c.pendiente)
        .toList();
    await ctx.repo.cuentas.registrarPago(
      pago: PagoCheckin(
        metodo: MetodoPago.efectivo,
        montoRecibido: 15,
        cuentaIds: [pendientes.single.id],
        lineas: const [
          LineaPago(
            metodo: MetodoPago.efectivo,
            montoUsd: 15,
            montoOriginal: 15,
            moneda: PagoMoneda.usd,
          ),
        ],
      ),
      cuentaIds: [pendientes.single.id],
      huespedId: huesped.id,
    );
    info = await ctx.repo.cuentas.infoPagoReserva(r.id);
    expect(info.pagada, isTrue);
    final pagos = await ctx.repo.cuentas.historialPagos(huesped.id);
    expect(pagos, hasLength(2));
    for (final p in pagos) {
      expect(p.notas, startsWith(notaOrigenAnticipoReserva));
      expect(p.reservaId, r.id);
    }

    // Al ingresar ya paga no cobra otra vez y no deja deuda.
    await ctx.repo.realizarCheckInCompleto(
      reservaId: r.id,
      titular: huesped,
      capacidadMax: 2,
      entradaAnticipada: false,
      pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 25),
    );
    expect((await ctx.repo.cuentas.resumen(huesped.id)).deuda, 0);
    expect((await ctx.repo.cuentas.resumen(huesped.id)).favor, 0);
    expect(await ctx.repo.cuentas.historialPagos(huesped.id), hasLength(2));

    // Cancelada no admite más abonos.
    final r2 = await ctx.repo.crearEstancia(
      habitacionId: ctx.hab2Id,
      fechaIngreso: ahora.add(const Duration(days: 5)),
      fechaSalida: ahora.add(const Duration(days: 6)),
      titular: huesped,
      capacidadMax: 2,
    );
    await ctx.repo.cancelarReserva(r2.id);
    expect(
      () => ctx.repo.registrarAbonoReserva(
        r2.id,
        pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 5),
      ),
      throwsException,
    );
  });
}
