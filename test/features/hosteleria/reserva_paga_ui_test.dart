import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/core/utils/formato_moneda.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_cuentas_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_turno_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_turnos_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/dialogs/abonar_reserva_dialog.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/habitacion_tile.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/pago_metodo_tile.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/reserva_pago_anticipado_seccion.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/reserva_pago_resumen_card.dart';

void main() {
  Future<
      ({
        SqliteDbBackend backend,
        HosteleriaRepository repo,
        int habId,
        Directory dir,
      })> preparar(WidgetTester tester, String prefijo) async {
    late SqliteDbBackend backend;
    late Directory dir;
    late int habId;
    // SQLite FFI hace I/O real (aislates/timers reales): debe correr en runAsync,
    // fuera del FakeAsync de testWidgets.
    await tester.runAsync(() async {
      SqliteDbBackend.initFFI();
      dir = await Directory.systemTemp.createTemp(prefijo);
      backend = SqliteDbBackend('${dir.path}/lycoris_reserva_paga_ui.db');
      await backend.open();
      await ensureTiposHabitacion(backend);
      await ensureMetodosPago(backend);
      await HosteleriaRepository(backend).cuentas.guardarTasaCambio(40);
      habId = await backend.insert('habitaciones', {
        'numero': '05',
        'piso': 'PB',
        'tipo': 'Matrimonial',
        'tipo_id': 2,
        'activo': 1,
        'estado': 'libre',
        'creado_en': DateTime.now().toIso8601String(),
      });
    });
    addTearDown(() async {
      HostelTurnoSesion.limpiar();
      try {
        await tester.runAsync(() async {
          await backend.db.close();
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
      } catch (_) {}
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    return (
      backend: backend,
      repo: HosteleriaRepository(backend),
      habId: habId,
      dir: dir,
    );
  }

  Future<void> asentar(WidgetTester tester, [int milisegundos = 250]) async {
    // Alternar event loop real (I/O de SQLite) con pumps (microtasks FakeAsync
    // y rebuilds) para completar cadenas de `await` secuenciales en initState.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(Duration(milliseconds: milisegundos ~/ 3)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump();
  }

  Future<void> montarAncho(WidgetTester tester, Widget hijo) async {
    tester.view.physicalSize = const Size(1500, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: SingleChildScrollView(child: hijo)),
        ),
      ),
    );
  }

  testWidgets(
      'ReservaPagoAnticipadoSeccion sugiere el total, agrega línea y arma PagoCheckin de anticipo',
      (tester) async {
    final ctx = await preparar(tester, 'hostel_rp_ui_sec_');
    AnticipoReservaSeleccion? seleccion;

    await montarAncho(
      tester,
      SizedBox(
        width: 760,
        child: ReservaPagoAnticipadoSeccion(
          repo: ctx.repo,
          total: 25,
          titularId: null,
          onChanged: (s) => seleccion = s,
        ),
      ),
    );
    await asentar(tester);

    expect(find.text('Dejar reserva paga'), findsOneWidget);
    expect(seleccion?.activo, isFalse);
    expect(find.byType(MetodoTile), findsNothing);

    // Marcar "Dejar reserva paga".
    await tester.tap(find.text('Dejar reserva paga'));
    await asentar(tester);

    expect(seleccion?.activo, isTrue);
    expect(find.byType(MetodoTile), findsWidgets);

    // Abrir Efectivo: sugiere 25.00 (el total de la reserva).
    final tileEfectivo = find.byWidgetPredicate(
      (w) => w is MetodoTile && w.metodo.codigo == MetodoPago.efectivo,
    );
    await tester.tap(tileEfectivo);
    await asentar(tester);

    expect(find.widgetWithText(TextField, '25.00'), findsOneWidget);

    await tester.tap(find.text('Agregar cobro'));
    await asentar(tester);

    expect(seleccion?.lineas, hasLength(1));
    expect(seleccion?.lineas.single.montoUsd, 25);
    expect(seleccion?.totalLineas, 25);

    final pago =
        seleccion?.construirPago(notaOrigen: notaOrigenAnticipoReserva);
    expect(pago, isNotNull);
    expect(pago!.montoRecibido, 25);
    expect(pago.notaOrigen, notaOrigenAnticipoReserva);
    expect(pago.pagarDeudasAnteriores, isFalse);

    // Al desmarcar no genera pago.
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(seleccion?.activo, isFalse);
    expect(seleccion?.construirPago(), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ReservaPagoResumenCard y HabitacionTile muestran Reserva paga y disparan cobrar',
      (tester) async {
    var cobrarTocado = 0;
    const info = ReservaPagoInfo(
      pagado: 25,
      pendiente: 0,
      pagada: true,
      tieneCargo: true,
    );

    await montarAncho(
      tester,
      SizedBox(
        width: 420,
        child: ReservaPagoResumenCard(
          info: info,
          favorDisponible: 5,
          onCobrar: () => cobrarTocado++,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Reserva paga'), findsOneWidget);
    expect(find.text(formatoMoneda(25)), findsOneWidget);
    expect(find.text(formatoMoneda(5)), findsOneWidget);
    expect(find.text('Pendiente de habitación'), findsOneWidget);
    await tester.tap(find.text('Agregar abono'));
    await tester.pump();
    expect(cobrarTocado, 1);

    const hab = Habitacion(
      id: 1,
      numero: '05',
      piso: 'PB',
      tipo: 'Matrimonial',
      capacidad: 2,
      estado: EstadoHabitacion.libre,
    );
    final ahora = DateTime.now();
    final reserva = HostelReserva(
      id: 11,
      habitacionId: hab.id,
      huespedId: 3,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      estado: HostelReservaEstado.reservada,
      huespedNombre: 'Ana Pérez',
    );

    await montarAncho(
      tester,
      SizedBox(
        width: 180,
        height: 210,
        child: HabitacionTile(
          habitacion: hab,
          reserva: reserva,
          reservaPaga: true,
          onTap: () {},
          onCambiarEstado: (_) {},
          onVerActivos: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Reserva paga'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AbonarReservaDialog registra el pago completo sobre reserva sin cargo y queda Reserva paga',
      (tester) async {
    final ctx = await preparar(tester, 'hostel_rp_ui_dlg_');
    late HostelHuesped huesped;
    late HostelReserva reserva;
    await tester.runAsync(() async {
      await ctx.repo.cuentas.guardarTasaCambio(40);
      final turnos = HostelTurnosRepository(ctx.backend);
      final uId = await ctx.backend.insert('hosteleria_usuarios', {
        'nombre': 'Cajera UI',
        'activo': 1,
        'creado_en': DateTime.now().toIso8601String(),
      });
      final sesionId = await turnos.abrirTurno(uId, cajaInicial: 50);
      HostelTurnoSesion.activar(sesion: sesionId, usuario: uId);
      huesped = await ctx.repo.saveHuesped(
        nombre: 'Luis',
        apellido: 'Gómez',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: 'V-19888777',
      );
      final ahora = DateTime.now();
      final inicio = DateTime(ahora.year, ahora.month, ahora.day + 2, 14);
      reserva = await ctx.repo.crearEstancia(
        habitacionId: ctx.habId,
        fechaIngreso: inicio,
        fechaSalida: inicio.add(const Duration(days: 1)),
        titular: huesped,
        capacidadMax: 2,
      );
    });
    expect(
      (await tester
              .runAsync(() => ctx.repo.cuentas.infoPagoReserva(reserva.id)))!
          .tieneCargo,
      isFalse,
    );

    tester.view.physicalSize = const Size(1400, 1300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    AbonoReservaResultado? resultadoDialogo;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  resultadoDialogo = await showAbonarReservaDialog(
                    context,
                    repo: ctx.repo,
                    reserva: reserva,
                    habitacion: Habitacion(
                      id: ctx.habId,
                      numero: '05',
                      piso: 'PB',
                      tipo: 'Matrimonial',
                      capacidad: 2,
                      estado: EstadoHabitacion.libre,
                    ),
                  );
                },
                child: const Text('Abrir pago'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir pago'));
    await asentar(tester, 400);

    expect(find.byType(AbonarReservaDialog), findsOneWidget);
    expect(
      find.text(
          'Sin pago anticipado: la habitación se cobrará al hacer check-in.'),
      findsOneWidget,
    );

    // Abrir Efectivo y aceptar el monto sugerido (25.00 de habitación).
    await tester.tap(find.byWidgetPredicate(
      (w) => w is MetodoTile && w.metodo.codigo == MetodoPago.efectivo,
    ));
    await asentar(tester);
    expect(find.widgetWithText(TextField, '25.00'), findsOneWidget);

    await tester.tap(find.text('Agregar cobro'));
    await asentar(tester);

    await tester.tap(find.text('Registrar cobro'));
    await asentar(tester, 600);
    await asentar(tester, 400);

    // Verificación en BD.
    final info = (await tester
        .runAsync(() => ctx.repo.cuentas.infoPagoReserva(reserva.id)))!;
    expect(info.pagada, isTrue);
    expect(info.pagado, 25);

    final pagos = (await tester
        .runAsync(() => ctx.repo.cuentas.historialPagos(huesped.id)))!;
    expect(pagos, hasLength(1));
    expect(pagos.single.notas ?? '', startsWith(notaOrigenAnticipoReserva));
    expect(pagos.single.reservaId, reserva.id);

    // Verificación en UI: badge Reserva paga dentro del modal.
    expect(find.text('Reserva paga'), findsWidgets);

    await tester.tap(find.text('Listo'));
    await asentar(tester);
    expect(find.byType(AbonarReservaDialog), findsNothing);
    expect(resultadoDialogo?.huboCobro, isTrue);
    expect(tester.takeException(), isNull);
  });
}
