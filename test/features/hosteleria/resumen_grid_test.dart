import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/core/utils/formato_moneda.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/cuenta_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_turno_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_turnos_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_providers.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_timeline_providers.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/hostel_rango_nav.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/hostel_vista_selector.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/resumen_grid_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? familiaFuente;
  setUpAll(() async {
    // flutter_test usa por defecto una fuente monoespaciada (1em por carácter)
    // que casi duplica el ancho del texto real. Cargamos Segoe UI para medir
    // con las métricas de fuente proporcional que usa la app en Windows.
    final archivo = File('C:/Windows/Fonts/segoeui.ttf');
    if (archivo.existsSync()) {
      const familia = 'SegoeUiTest';
      final loader = FontLoader(familia)
        ..addFont(archivo.readAsBytes().then(
              (bytes) => ByteData.view(
                bytes.buffer,
                bytes.offsetInBytes,
                bytes.lengthInBytes,
              ),
            ));
      await loader.load();
      familiaFuente = familia;
    }
  });

  final hoy = DateTime(2026, 12, 28, 15);

  HostelReserva reserva({
    required int id,
    required int habitacionId,
    required HostelReservaEstado estado,
    required DateTime inicio,
    required DateTime fin,
    ModalidadEstancia modalidad = ModalidadEstancia.noche,
  }) =>
      HostelReserva(
        id: id,
        habitacionId: habitacionId,
        huespedId: 100 + id,
        fechaIngreso: inicio,
        fechaSalida: fin,
        estado: estado,
        modalidad: modalidad,
      );

  HostelEstado estadoMuestra() {
    final d = DateTime(2026, 12, 28);
    return HostelEstado(
      habitaciones: const [
        Habitacion(id: 1, numero: '01'),
        Habitacion(id: 2, numero: '02'),
        Habitacion(id: 3, numero: '03'),
        Habitacion(id: 4, numero: '04'),
        Habitacion(id: 5, numero: '05', estado: EstadoHabitacion.aseo),
        Habitacion(id: 6, numero: '06', estado: EstadoHabitacion.mantenimiento),
        Habitacion(id: 7, numero: '07'),
        // Aunque esté marcada en aseo operativamente, si tiene estancia
        // ocupada la tarjeta la pinta ocupada (misma prioridad del grid).
        Habitacion(id: 8, numero: '08', estado: EstadoHabitacion.aseo),
        Habitacion(id: 9, numero: '09'),
      ],
      reservasActivas: [
        reserva(
          id: 1,
          habitacionId: 1,
          estado: HostelReservaEstado.ocupada,
          inicio: d,
          fin: d.add(const Duration(days: 2)),
        ),
        // Ocupada por horas (OP) también es habitación ocupada.
        reserva(
          id: 2,
          habitacionId: 2,
          estado: HostelReservaEstado.ocupada,
          inicio: d,
          fin: d,
          modalidad: ModalidadEstancia.horas,
        ),
        // Reserva que cubre hoy: se pinta naranja en el grid.
        reserva(
          id: 3,
          habitacionId: 3,
          estado: HostelReservaEstado.reservada,
          inicio: d.subtract(const Duration(days: 1)),
          fin: d.add(const Duration(days: 1)),
        ),
        // Reserva para mañana: hoy la habitación se ve libre pero sigue
        // contando en el total de reservas activas.
        reserva(
          id: 4,
          habitacionId: 4,
          estado: HostelReservaEstado.reservada,
          inicio: d.add(const Duration(days: 1)),
          fin: d.add(const Duration(days: 3)),
        ),
        reserva(
          id: 8,
          habitacionId: 8,
          estado: HostelReservaEstado.ocupada,
          inicio: d,
          fin: d.add(const Duration(days: 1)),
        ),
        // Cancelada/finalizada no cuenta ni como reserva ni ocupa tarjeta.
        reserva(
          id: 9,
          habitacionId: 9,
          estado: HostelReservaEstado.cancelada,
          inicio: d,
          fin: d.add(const Duration(days: 1)),
        ),
      ],
      totalesCuentas: const CuentasTotalesResumen(
        deudaCantidad: 4,
        deudaTotal: 185.5,
        deudaClientes: 3,
        favorCantidad: 2,
        favorTotal: 40,
        favorClientes: 2,
      ),
    );
  }

  group('ResumenHabitacionesGrid (cálculo puro)', () {
    test('respeta la prioridad visual del grid y la partición exacta', () {
      final r = ResumenHabitacionesGrid.desde(estadoMuestra(), ahora: hoy);

      expect(r.total, 9);
      expect(r.ocupadas, 3); // hab 1, 2 (OP) y 8
      expect(r.reservadasHoy, 1); // hab 3
      expect(r.aseo, 1); // hab 5 (hab 8 está ocupada y manda estancia)
      expect(r.mantenimiento, 1); // hab 6
      expect(r.libres, 3); // hab 4 (reserva mañana), 7 y 9 (cancelada)

      // Ninguna habitación queda fuera ni se cuenta dos veces.
      expect(
        r.ocupadas + r.reservadasHoy + r.aseo + r.mantenimiento + r.libres,
        r.total,
      );

      expect(r.vendidas, 4); // 3 ocupadas + 1 reservada que cubre hoy
      expect(r.reservasTotales, 2); // reservas 3 y 4 (cancelada excluida)
      expect(r.cuentasPendientes, 4);
      expect(r.montoPendiente, 185.5);
      expect(r.clientesConDeuda, 3);
      expect(r.saldosAFavor, 2);
      expect(r.montoAFavor, 40);
      expect(r.clientesConFavor, 2);
    });
  });

  group('totalesPendientes y HostelEstado (SQLite local)', () {
    test('suma solo saldos pendientes y excluye asientos ya pagados', () async {
      SqliteDbBackend.initFFI();
      final dir = await Directory.systemTemp.createTemp('hostel_tot_grid_');
      final backend = SqliteDbBackend('${dir.path}/tot.db');
      await backend.open();
      addTearDown(() async {
        HostelTurnoSesion.limpiar();
        try {
          await backend.db.close();
        } catch (_) {}
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      await ensureTiposHabitacion(backend);
      await ensureMetodosPago(backend);
      await backend.insert('habitaciones', {
        'numero': '01',
        'tipo': 'Matrimonial',
        'tipo_id': 2,
        'activo': 1,
        'estado': 'libre',
        'creado_en': DateTime.now().toIso8601String(),
      });
      final repo = HosteleriaRepository(backend);

      final uId = await backend.insert('hosteleria_usuarios', {
        'nombre': 'Cajera',
        'activo': 1,
        'creado_en': DateTime.now().toIso8601String(),
      });
      final sesionId =
          await HostelTurnosRepository(backend).abrirTurno(uId, cajaInicial: 0);
      HostelTurnoSesion.activar(sesion: sesionId, usuario: uId);

      final vacios = await repo.cuentas.totalesPendientes();
      expect(vacios.deudaCantidad, 0);
      expect(vacios.deudaTotal, 0);
      expect(vacios.favorCantidad, 0);
      expect(vacios.favorTotal, 0);

      final a = await repo.saveHuesped(
        nombre: 'Ana',
        apellido: 'Uno',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: 'V-10000001',
      );
      final b = await repo.saveHuesped(
        nombre: 'Beto',
        apellido: 'Dos',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: 'V-10000002',
      );
      final c = await repo.saveHuesped(
        nombre: 'Cris',
        apellido: 'Tres',
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: 'V-10000003',
      );

      final cA1 = await repo.cuentas.agregar(
          huespedId: a.id,
          tipo: CuentaTipo.deuda,
          monto: 100,
          descripcion: 'Hab A1');
      await repo.cuentas.agregar(
          huespedId: a.id,
          tipo: CuentaTipo.deuda,
          monto: 50,
          descripcion: 'Consumo A');
      await repo.cuentas.agregar(
          huespedId: a.id,
          tipo: CuentaTipo.favor,
          monto: 20,
          descripcion: 'Exceso A');

      final cB1 = await repo.cuentas.agregar(
          huespedId: b.id,
          tipo: CuentaTipo.deuda,
          monto: 30,
          descripcion: 'Hab B');
      await repo.cuentas.agregar(
          huespedId: b.id,
          tipo: CuentaTipo.favor,
          monto: 15.5,
          descripcion: 'Favor B1');
      await repo.cuentas.agregar(
          huespedId: b.id,
          tipo: CuentaTipo.favor,
          monto: 10,
          descripcion: 'Favor B2');

      final cC1 = await repo.cuentas.agregar(
          huespedId: c.id,
          tipo: CuentaTipo.deuda,
          monto: 80,
          descripcion: 'Hab C');

      // C paga su deuda de 80 completa -> queda fuera de pendientes.
      await repo.cuentas.registrarPago(
        pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 80),
        cuentaIds: [cC1],
        huespedId: c.id,
      );
      // A abona 40 de sus 100 -> quedan 60 pendientes en esa cuenta.
      await repo.cuentas.registrarPago(
        pago: const PagoCheckin(metodo: MetodoPago.efectivo, montoRecibido: 40),
        cuentaIds: [cA1],
        huespedId: a.id,
      );

      final t1 = await repo.cuentas.totalesPendientes();
      expect(t1.deudaCantidad, 3); // 60 (A) + 50 (A) + 30 (B)
      expect(
          t1.deudaTotal, closeTo(140, 0.001)); // 60 + 50 + 30, no suma pagada
      expect(t1.deudaClientes, 2); // A y B, C ya pagó
      expect(t1.favorCantidad, 3); // 20 (A) + 15.5 (B) + 10 (B)
      expect(t1.favorTotal, closeTo(45.5, 0.001));
      expect(t1.favorClientes, 2); // A y B

      // B aplica su saldo a favor (25.5) contra su cuenta de 30 -> le quedan 4.5.
      await repo.cuentas.registrarPago(
        pago: const PagoCheckin(
          metodo: MetodoPago.efectivo,
          montoRecibido: 0,
          usarSaldoFavor: true,
        ),
        cuentaIds: [cB1],
        huespedId: b.id,
      );

      final t2 = await repo.cuentas.totalesPendientes();
      expect(t2.favorCantidad, 1); // solo queda el favor de A (20)
      expect(t2.favorTotal, closeTo(20, 0.001));
      expect(t2.favorClientes, 1);
      expect(t2.deudaCantidad, 3);
      expect(t2.deudaTotal, closeTo(114.5, 0.001)); // 60 + 50 + 4.5

      // El provider del grid expone los totales junto con habitaciones/reservas.
      final container = ProviderContainer(
        overrides: [hosteleriaRepoProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final estado = await container.read(hostelEstadoProvider.future);
      expect(estado.habitaciones, hasLength(1));
      expect(estado.totalesCuentas.deudaCantidad, 3);
      expect(estado.totalesCuentas.deudaTotal, closeTo(114.5, 0.001));
      expect(estado.totalesCuentas.favorTotal, closeTo(20, 0.001));
    });
  });

  group('ResumenGridBar (widget)', () {
    Future<void> montarEnFila(
      WidgetTester tester, {
      required double anchoPantalla,
      required double anchoIzq,
      required double anchoDer,
      Brightness brillo = Brightness.light,
      VoidCallback? onVerCuentas,
    }) async {
      tester.view.physicalSize = Size(anchoPantalla, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: brillo,
            fontFamily: familiaFuente,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    SizedBox(width: anchoIzq, height: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Center(
                        child: ResumenGridBar(
                          estado: estadoMuestra(),
                          ahora: hoy,
                          onVerCuentas: onVerCuentas,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(width: anchoDer, height: 40),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('muestra todos los totales y montos sin overflow en desktop',
        (tester) async {
      var clics = 0;
      // Con los chips ampliados (3e38fd5) el contenido necesita ~1334px: a
      // 1366 la barra hace scroll por diseño. En desktop amplio caben
      // completos, centrados y en una sola línea.
      await montarEnFila(
        tester,
        anchoPantalla: 1800,
        anchoIzq: 265,
        anchoDer: 120,
        onVerCuentas: () => clics++,
      );

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('resumen_valor_total')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resumen_valor_total')))
            .data,
        '9',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resumen_valor_ocupadas')))
            .data,
        '3',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resumen_valor_aseo')))
            .data,
        '1',
      );
      expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey('resumen_valor_mantenimiento')))
            .data,
        '1',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resumen_valor_libres')))
            .data,
        '3',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resumen_valor_vendidas')))
            .data,
        '4',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resumen_valor_reservas')))
            .data,
        '2',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resumen_valor_cuentas')))
            .data,
        '4',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resumen_extra_cuentas')))
            .data,
        formatoMoneda(185.5),
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('resumen_valor_favor')))
            .data,
        formatoMoneda(40),
      );
      expect(
        find.byKey(const ValueKey('resumen_extra_favor')),
        findsNothing,
      );

      // Solo cuentas pendientes y saldo a favor muestran etiqueta visible.
      for (final label in ['Cuentas pend.', 'Saldo a favor']) {
        expect(find.text(label), findsOneWidget,
            reason: 'Debe verse la etiqueta $label');
      }
      for (final label in [
        'Total',
        'Ocupadas',
        'Aseo',
        'Mantenimiento',
        'Libres',
        'Vendidas',
        'Reservas',
      ]) {
        expect(find.text(label), findsNothing,
            reason: 'No debe verse la etiqueta $label');
      }

      // Todos los chips quedan dentro de la pantalla, en UNA sola línea y
      // sin quedar recortados por scroll.
      final barRect = tester.getRect(find.byType(ResumenGridBar));
      double? centroY;
      for (final id in [
        'total',
        'ocupadas',
        'aseo',
        'mantenimiento',
        'libres',
        'vendidas',
        'reservas',
        'cuentas',
        'favor',
      ]) {
        final rect = tester.getRect(find.byKey(ValueKey('resumen_chip_$id')));
        expect(rect.left, greaterThanOrEqualTo(barRect.left - 1), reason: id);
        expect(rect.right, lessThanOrEqualTo(barRect.right + 1), reason: id);
        centroY ??= rect.center.dy;
        expect(rect.center.dy, closeTo(centroY, 1),
            reason: '$id debe estar en la misma línea');
      }

      // Centrado dentro del espacio entre los botones de vista y Reservar.
      final centroBarra = tester.getCenter(find.byType(ResumenGridBar)).dx;
      const esperadoCentro = (16 + 265 + 12 + 1800 - 16 - 120 - 12) / 2;
      expect(centroBarra, closeTo(esperadoCentro, 1));

      // Los chips de cuentas abren la sección de cuentas.
      await tester.tap(find.byKey(const ValueKey('resumen_chip_cuentas')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('resumen_chip_favor')));
      await tester.pump();
      expect(clics, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'en espacio reducido no desborda, hace scroll y se ve en oscuro',
        (tester) async {
      await montarEnFila(
        tester,
        anchoPantalla: 1000,
        anchoIzq: 350,
        anchoDer: 120,
        brillo: Brightness.dark,
      );

      expect(tester.takeException(), isNull);
      final anchoBarra = tester.getSize(find.byType(ResumenGridBar)).width;
      const slotDisponible = 1000 - 32 - 350 - 12 - 120 - 12;
      expect(anchoBarra, lessThanOrEqualTo(slotDisponible + 0.5));
      // Está más ancha la fila de cuentas que el slot: tiene scroll propio.
      final scrollable = find.ancestor(
        of: find.byKey(const ValueKey('resumen_chip_favor')),
        matching: find.byType(SingleChildScrollView),
      );
      expect(scrollable, findsOneWidget);

      // Haciendo scroll hasta el final se alcanza a ver "Saldo a favor".
      await tester.drag(scrollable, const Offset(-2000, 0));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('resumen_chip_favor')),
          matching: find.text('Saldo a favor'),
        ),
        findsOneWidget,
      );
      final chipFavorVisible = tester.getRect(
        find.byKey(const ValueKey('resumen_chip_favor')),
      );
      expect(chipFavorVisible.right, lessThanOrEqualTo(1000 - 16 + 1));
    });

    testWidgets('junto a los controles reales cabe completo y centrado a 1800',
        (tester) async {
      // Con los chips ampliados el contenido ya no cabe a 1366 (la barra
      // hace scroll por diseño); se verifica el encaje completo en desktop
      // amplio junto a los controles reales.
      tester.view.physicalSize = const Size(1800, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final vista in HostelVista.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              brightness: Brightness.light,
              fontFamily: familiaFuente,
            ),
            home: Scaffold(
              body: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HostelVistaSelector(
                          vista: vista,
                          onChanged: (_) {},
                        ),
                        if (vista != HostelVista.actual) ...[
                          const SizedBox(width: 12),
                          HostelRangoNav(
                            vista: vista,
                            ancla: hoy,
                            onMover: (_) {},
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Center(
                        child: ResumenGridBar(
                          estado: estadoMuestra(),
                          ahora: hoy,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: () {},
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Reservar'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'Vista $vista');

        final barRect = tester.getRect(find.byType(ResumenGridBar));

        // Debe quedar centrado en el espacio entre el selector/rango y el
        // botón Reservar, sin importar la vista.
        final rangoFinder = find.byType(HostelRangoNav);
        final izqControles = rangoFinder.evaluate().isNotEmpty
            ? tester.getRect(rangoFinder).right
            : tester.getRect(find.byType(HostelVistaSelector)).right;
        final derBotonReservar =
            tester.getRect(find.widgetWithText(FilledButton, 'Reservar')).left;
        final centroSlot = ((izqControles + 12) + (derBotonReservar - 12)) / 2;
        expect(barRect.center.dx, closeTo(centroSlot, 1),
            reason: 'No está centrado en $vista');

        // Verificar que cada chip es completamente visible dentro de la
        // barra (sin quedar recortado por scroll horizontal) y en una sola
        // línea. Solo en la vista Actual: en Semana/Mes el navegador de rango
        // deja menos espacio y la barra hace scroll por diseño.
        if (vista == HostelVista.actual) {
          double? centroY;
          for (final id in [
            'total',
            'ocupadas',
            'aseo',
            'mantenimiento',
            'libres',
            'vendidas',
            'reservas',
            'cuentas',
            'favor',
          ]) {
            final chipFinder = find.byKey(ValueKey('resumen_chip_$id'));
            final rect = tester.getRect(chipFinder);
            expect(rect.left, greaterThanOrEqualTo(barRect.left - 1),
                reason: '$id izquierda fuera en $vista: $rect vs $barRect');
            expect(rect.right, lessThanOrEqualTo(barRect.right + 1),
                reason: '$id derecha fuera en $vista: $rect vs $barRect');
            centroY ??= rect.center.dy;
            expect(rect.center.dy, closeTo(centroY, 1),
                reason: '$id fuera de la línea en $vista');
          }
        }
      }
    });

    testWidgets('al pasar el cursor muestra el nombre de cada indicador',
        (tester) async {
      await montarEnFila(
        tester,
        anchoPantalla: 1366,
        anchoIzq: 200,
        anchoDer: 100,
      );

      // Cada chip tiene un Tooltip cuyo mensaje empieza con su nombre.
      const nombres = {
        'total': 'Total',
        'ocupadas': 'Ocupadas',
        'aseo': 'Aseo',
        'mantenimiento': 'Mantenimiento',
        'libres': 'Libres',
        'vendidas': 'Vendidas',
        'reservas': 'Reservas',
        'cuentas': 'Cuentas pendientes',
        'favor': 'Saldo a favor',
      };
      for (final entry in nombres.entries) {
        final chip = find.byKey(ValueKey('resumen_chip_${entry.key}'));
        final tooltipFinder = find.ancestor(
          of: chip,
          matching: find.byType(Tooltip),
        );
        expect(tooltipFinder, findsOneWidget, reason: entry.key);
        final tooltip = tester.widget<Tooltip>(tooltipFinder);
        expect(tooltip.message, isNotNull);
        expect(tooltip.message!, startsWith('${entry.value}:'),
            reason: 'Tooltip de ${entry.key}: ${tooltip.message}');
      }

      // Hover real con mouse sobre "Ocupadas" muestra el nombre en pantalla.
      final gesto = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesto.addPointer(location: const Offset(5, 5));
      addTearDown(gesto.removePointer);
      await tester.pump();
      await gesto.moveTo(
        tester.getCenter(find.byKey(const ValueKey('resumen_chip_ocupadas'))),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Ocupadas: 3', findRichText: true),
        findsWidgets,
      );

      // Al pasar a "Libres" cambia el tooltip al nombre correspondiente.
      await gesto.moveTo(
        tester.getCenter(find.byKey(const ValueKey('resumen_chip_libres'))),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Libres: 3', findRichText: true),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
