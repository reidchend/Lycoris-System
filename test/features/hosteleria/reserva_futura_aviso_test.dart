import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/dialogs/checkin_reserva_dialog.dart';

void main() {
  Future<
      ({
        SqliteDbBackend backend,
        HosteleriaRepository repo,
        Habitacion hab,
        Habitacion otra,
      })> preparar(String prefijo) async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp(prefijo);
    final backend = SqliteDbBackend('${dir.path}/lycoris_aviso.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await ensureTiposHabitacion(backend);
    await ensureMetodosPago(backend);
    final creado = DateTime.now().toIso8601String();
    final habId = await backend.insert('habitaciones', {
      'numero': '02',
      'piso': 'PB',
      'tipo': 'Matrimonial',
      'tipo_id': 2,
      'activo': 1,
      'estado': 'libre',
      'creado_en': creado,
    });
    final otraId = await backend.insert('habitaciones', {
      'numero': '03',
      'piso': 'PB',
      'tipo': 'Matrimonial',
      'tipo_id': 2,
      'activo': 1,
      'estado': 'libre',
      'creado_en': creado,
    });
    final repo = HosteleriaRepository(backend);
    final habitaciones = await repo.getHabitaciones();
    return (
      backend: backend,
      repo: repo,
      hab: habitaciones.firstWhere((h) => h.id == habId),
      otra: habitaciones.firstWhere((h) => h.id == otraId),
    );
  }

  Future<HostelHuesped> huesped(
    HosteleriaRepository repo,
    String nombre,
    String documento,
  ) =>
      repo.saveHuesped(
        nombre: nombre,
        apellido: 'Prueba',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: documento,
      );

  test('detecta reservas activas desde mañana y omite canceladas y la actual',
      () async {
    final ctx = await preparar('hostel_aviso_query_');
    final hoy = DateTime(2026, 12, 20);
    final manana = DateTime(2026, 12, 21);
    final huespedActual = await huesped(ctx.repo, 'Ana', 'V-40000001');
    final huespedFuturo = await huesped(ctx.repo, 'Luis', 'V-40000002');
    final huespedCancelado = await huesped(ctx.repo, 'Carlos', 'V-40000003');

    await ctx.repo.crearEstancia(
      habitacionId: ctx.hab.id,
      fechaIngreso: hoy,
      fechaSalida: manana,
      titular: huespedActual,
      capacidadMax: 2,
    );
    final futura = await ctx.repo.crearEstancia(
      habitacionId: ctx.hab.id,
      fechaIngreso: manana,
      fechaSalida: DateTime(2026, 12, 22),
      titular: huespedFuturo,
      capacidadMax: 2,
    );
    final cancelada = await ctx.repo.crearEstancia(
      habitacionId: ctx.hab.id,
      fechaIngreso: manana,
      fechaSalida: DateTime(2026, 12, 22),
      titular: huespedCancelado,
      capacidadMax: 2,
    );
    await ctx.repo.cancelarReserva(cancelada.id);
    await ctx.repo.crearEstancia(
      habitacionId: ctx.otra.id,
      fechaIngreso: manana,
      fechaSalida: DateTime(2026, 12, 22),
      titular: huespedCancelado,
      capacidadMax: 2,
    );

    final futuras = await ctx.repo.getReservasFuturasDeHabitacion(
      ctx.hab.id,
      referencia: DateTime(2026, 12, 20, 15, 30),
    );
    expect(futuras.map((r) => r.id), [futura.id]);
    expect(futuras.single.huespedNombre, 'Luis');

    expect(
      await ctx.repo.getReservasFuturasDeHabitacion(
        ctx.hab.id,
        referencia: hoy,
        excluirReservaId: futura.id,
      ),
      isEmpty,
    );
  });

  testWidgets(
      'al abrir check-in avisa reserva para mañana y espera confirmación OK',
      (tester) async {
    late final ({
      SqliteDbBackend backend,
      HosteleriaRepository repo,
      Habitacion hab,
      Habitacion otra,
    }) ctx;
    await tester.runAsync(() async {
      ctx = await preparar('hostel_aviso_ui_');
    });
    final ahora = DateTime.now();
    final manana = DateTime(ahora.year, ahora.month, ahora.day + 1, 12);
    late final HostelHuesped titularHoy;
    await tester.runAsync(() async {
      titularHoy = await huesped(ctx.repo, 'Ana', 'V-40000010');
      final titularFuturo = await huesped(ctx.repo, 'Luis', 'V-40000011');
      await ctx.repo.crearEstancia(
        habitacionId: ctx.hab.id,
        fechaIngreso: manana,
        fechaSalida: manana.add(const Duration(days: 1)),
        titular: titularFuturo,
        capacidadMax: 2,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCheckinReservaDialog(
                context,
                repo: ctx.repo,
                habitaciones: [ctx.hab, ctx.otra],
                modo: CheckinModo.checkinDirecto,
                habitacionFija: ctx.hab,
                titularExistente: titularHoy,
              ),
              child: const Text('Abrir check-in'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir check-in'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(
      find.text('Habitación 02 reservada para mañana'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
          'Debe notificar al huésped o cambiar la reserva de habitación.'),
      findsWidgets,
    );
    expect(find.textContaining('Luis'), findsOneWidget);
    expect(find.textContaining('Check-in directo'), findsNothing);

    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.text('Habitación 02 reservada para mañana'), findsNothing);
    expect(find.textContaining('Check-in directo'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
