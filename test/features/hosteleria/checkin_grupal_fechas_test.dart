import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_estancia_calculos.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';

/// Cubre el flujo de fechas que ejecuta `CheckinGrupalDialog._finalizar`:
/// la salida seleccionada debe guíar el monto final y guardarse en la
/// reserva. `fecha_fin` se almacena como fecha (YYYY-MM-DD) y se relee a
/// medianoche, por lo que las comparaciones son por día.
///
/// Regla de negocio fijada por `entrada_anticipada_local_test.dart`: una
/// llegada de madrugada (00:00-05:59) sale a las 12:00 del mismo día con una
/// noche, aunque se solicite una fecha posterior. El diálogo evita fabricar
/// esa llegada conservando la hora real al elegir el día de ingreso
/// (`showDatePicker` devuelve medianoche).
void main() {
  Future<({SqliteDbBackend backend, HosteleriaRepository repo, int habA})>
      preparar(String prefijo) async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp(prefijo);
    final backend = SqliteDbBackend('${dir.path}/lycoris_fechas.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await ensureTiposHabitacion(backend);
    await ensureMetodosPago(backend);
    final ahora = DateTime.now().toIso8601String();
    final habA = await backend.insert('habitaciones', {
      'numero': '01',
      'piso': 'PB',
      'tipo': 'Matrimonial',
      'tipo_id': 2,
      'activo': 1,
      'estado': 'libre',
      'creado_en': ahora,
    });
    return (backend: backend, repo: HosteleriaRepository(backend), habA: habA);
  }

  bool mismoDia(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  test('check-in vespertino guarda la salida seleccionada y cobra sus noches',
      () async {
    final ctx = await preparar('fechas_tarde_');
    final repo = ctx.repo;
    final huesped = await repo.saveHuesped(
      nombre: 'Ana',
      tipoDocumento: DocumentoTipo.cedula,
      numeroDocumento: 'V-77777777',
    );

    // El diálogo corre a las 17:00 y el usuario elige salir el día siguiente
    // al siguiente a las 12:00 (2 noches).
    final ingreso = DateTime(2026, 12, 30, 17, 0);
    final salida = DateTime(2027, 1, 1, 12, 0);

    final reserva = await repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ingreso,
      fechaSalida: salida,
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      modalidad: ModalidadEstancia.noche,
      noches: 2,
      entradaAnticipada: true,
    );

    // La fecha de salida seleccionada debe quedar guardada (mismo día).
    expect(mismoDia(reserva.fechaSalida, salida), isTrue,
        reason: 'fecha_fin guardado: ${reserva.fechaSalida}');
    // El monto debe reflejar 2 noches (tipo 2 = 25/noche => 50).
    final deudas = await repo.cuentas.deudaPendientePorReserva();
    expect(deudas[reserva.id], closeTo(50, 0.005));
  });

  test('la salida solicitada nunca es anterior al mínimo de la regla', () {
    // Llegada vespertina: el mínimo es 12:00 del día siguiente aunque se
    // pida "hoy".
    final salida = salidaParaEstancia(
      entrada: DateTime(2026, 12, 30, 17, 0),
      fechaSalidaSolicitada: DateTime(2026, 12, 30),
      aceptaAnticipada: true,
    );
    expect(salida, DateTime(2026, 12, 31, 12, 0));
  });

  test('llegada de madrugada aplica la regla aunque se pida fecha posterior',
      () async {
    // Regla fijada por entrada_anticipada_local_test.dart: llegada 00:00-05:59
    // => salida 12:00 del mismo día, una noche. El diálogo no debe enviar una
    // llegada de madrugada fabricada por showDatePicker (medianoche): ahora
    // conserva la hora real del día.
    final ctx = await preparar('fechas_madrugada_');
    final repo = ctx.repo;
    final huesped = await repo.saveHuesped(
      nombre: 'Luis',
      tipoDocumento: DocumentoTipo.cedula,
      numeroDocumento: 'V-88888888',
    );

    final reserva = await repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: DateTime(2026, 12, 30, 2), // 02:00, madrugada real
      fechaSalida: DateTime(2027, 1, 1, 12, 0), // petición posterior
      titular: huesped,
      capacidadMax: 2,
      ocupar: true,
      modalidad: ModalidadEstancia.noche,
      entradaAnticipada: true,
    );

    expect(mismoDia(reserva.fechaSalida, DateTime(2026, 12, 30)), isTrue,
        reason: 'la regla de madrugada fija la salida del mismo día');
    final deudas = await repo.cuentas.deudaPendientePorReserva();
    expect(deudas[reserva.id], closeTo(25, 0.005),
        reason: 'una sola noche por regla de madrugada');
  });

  test('realizarCheckInCompleto guarda la salida seleccionada y sus noches',
      () async {
    final ctx = await preparar('fechas_checkin_');
    final repo = ctx.repo;
    final huesped = await repo.saveHuesped(
      nombre: 'Pedro',
      tipoDocumento: DocumentoTipo.cedula,
      numeroDocumento: 'V-99999999',
    );

    // Reserva futura previa (como las que trae el grid).
    final reserva = await repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: DateTime(2026, 12, 30, 15, 0),
      fechaSalida: DateTime(2026, 12, 31, 12, 0),
      titular: huesped,
      capacidadMax: 2,
      ocupar: false,
    );

    final actualizada = await repo.realizarCheckInCompleto(
      reservaId: reserva.id,
      titular: huesped,
      capacidadMax: 2,
      modalidad: ModalidadEstancia.noche,
      fechaIngreso: DateTime(2026, 12, 30, 17, 0),
      fechaSalida: DateTime(2027, 1, 1, 12, 0), // 2 noches
      entradaAnticipada: true,
    );

    expect(mismoDia(actualizada.fechaSalida, DateTime(2027, 1, 1)), isTrue,
        reason: 'fecha_fin guardado: ${actualizada.fechaSalida}');
    final deudas = await repo.cuentas.deudaPendientePorReserva();
    expect(deudas[reserva.id], closeTo(50, 0.005));
  });
}
