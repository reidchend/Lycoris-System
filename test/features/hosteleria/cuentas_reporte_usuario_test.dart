import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/cuenta_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';

/// Reproduce EXACTAMENTE el reporte del usuario:
/// - Estancia A: Daniel, Hab 35, check-in, paga exacto, check-out mismo día.
/// - Estancia B: Kelvin (cliente DISTINTO), Hab 35, mismo día, paga $75 ($50 a favor).
/// - Renovación de B: consume el saldo a favor de $50.
/// Verifica que Daniel NO aparezca con saldo a favor en el panel de Cuentas.
void main() {
  Future<({SqliteDbBackend backend, HosteleriaRepository repo, int habId})>
      preparar() async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('cuentas_reporte_');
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

  Future<HostelHuesped> crearHuesped(
    HosteleriaRepository repo, {
    required String nombre,
    required String doc,
  }) => repo.saveHuesped(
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
    montoRecibido: 75, // $25 deuda + $50 sobrante a favor
  );
  const consumirFavor = PagoCheckin(
    metodo: MetodoPago.efectivo,
    montoRecibido: 0,
    usarSaldoFavor: true,
  );

  test('reporte: cliente distinto, mismo dia, misma habitacion - Daniel no debe ver el saldo de Kelvin', () async {
    final ctx = await preparar();
    final base = DateTime(2026, 12, 27, 14, 0);

    // === ESTANCIA A: Daniel ===
    final daniel = await crearHuesped(ctx.repo, nombre: 'Daniel', doc: 'V-11111111');
    final reservaA = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: base,
      fechaSalida: base.add(const Duration(days: 1)),
      titular: daniel,
      capacidadMax: 2,
      ocupar: true,
      pago: pagoExacto,
    );
    // Daniel se retira, cuenta saldada.
    await ctx.repo.realizarCheckOut(reservaA.id, habitacionId: ctx.habId);

    final resumenDanielAntes = await ctx.repo.cuentas.resumen(daniel.id);
    expect(resumenDanielAntes.favor, equals(0.0));
    expect(resumenDanielAntes.deuda, equals(0.0));

    // === ESTANCIA B: Kelvin (cliente distinto) ===
    final kelvin = await crearHuesped(ctx.repo, nombre: 'Kelvin', doc: 'V-22222222');
    final reservaB = await ctx.repo.crearEstancia(
      habitacionId: ctx.habId,
      fechaIngreso: base.add(const Duration(hours: 6)),
      fechaSalida: base.add(const Duration(days: 1, hours: 6)),
      titular: kelvin,
      capacidadMax: 2,
      ocupar: true,
      pago: pagoConFavor,
    );

    // Kelvin tiene $50 a favor de su propia estancia.
    final resumenKelvin = await ctx.repo.cuentas.resumen(kelvin.id);
    expect(resumenKelvin.favor, equals(50.0));
    expect(resumenKelvin.deuda, equals(0.0));

    // Daniel sigue en $0.
    final resumenDanielDespues = await ctx.repo.cuentas.resumen(daniel.id);
    expect(resumenDanielDespues.favor, equals(0.0));
    expect(resumenDanielDespues.deuda, equals(0.0));

    // Cada estancia aislada por reserva_id.
    final resumenA =
        await ctx.repo.cuentas.resumenPorReserva(reservaA.id, daniel.id);
    expect(resumenA.favor, equals(0.0));
    expect(resumenA.deuda, equals(0.0));

    final resumenB =
        await ctx.repo.cuentas.resumenPorReserva(reservaB.id, kelvin.id);
    expect(resumenB.favor, equals(50.0));
    expect(resumenB.deuda, equals(0.0));

    // === RENOVACION de la estancia B de Kelvin, consumiendo su saldo a favor ===
    final renovacion = await ctx.repo.renovarEstancia(
      reservaId: reservaB.id,
      noches: 1,
      pago: consumirFavor,
    );
    expect(renovacion.cuentaId, isNotNull);

    final despuesRenovacion = await ctx.repo.cuentas.resumen(kelvin.id);
    // Quedan $25 a favor de Kelvin ($50 - $25 de renovacion).
    expect(despuesRenovacion.favor, equals(25.0));
    expect(despuesRenovacion.deuda, equals(0.0));

    // Daniel sigue en $0, no aparece con el saldo de Kelvin.
    final danielFinal = await ctx.repo.cuentas.resumen(daniel.id);
    expect(danielFinal.favor, equals(0.0));
    expect(danielFinal.deuda, equals(0.0));

    // Los pagos de Daniel son solo los suyos.
    final pagosDaniel = await ctx.repo.cuentas.historialPagos(daniel.id);
    expect(
      pagosDaniel.every((p) => p.huespedId == daniel.id),
      isTrue,
    );

    // Los pagos de Kelvin son solo los suyos.
    final pagosKelvin = await ctx.repo.cuentas.historialPagos(kelvin.id);
    expect(
      pagosKelvin.every((p) => p.huespedId == kelvin.id),
      isTrue,
    );
  });
}
