import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/hostel_vista.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/hostel_nav_island.dart';

void main() {
  testWidgets(
      'la isla se abre, muestra secciones y vistas, y se cierra al elegir',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var abierto = false;
    var seccion = 0;
    var vista = HostelVista.actual;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Stack(
              children: [
                HostelNavIslandOverlay(
                  abierto: abierto,
                  top: 8,
                  seccion: seccion,
                  vista: vista,
                  onToggle: () => setState(() => abierto = !abierto),
                  onClose: () => setState(() => abierto = false),
                  onSeccionChanged: (i) => setState(() {
                    seccion = i;
                    abierto = false;
                  }),
                  onVistaChanged: (v) => setState(() {
                    vista = v;
                    abierto = false;
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Colapsada: solo se ve el resumen de la sección activa.
    expect(
        find.byKey(const Key('hostel_nav_island_colapsada')), findsOneWidget);
    expect(find.byKey(const Key('hostel_nav_island_abierta')), findsNothing);
    expect(find.text('Habitaciones'), findsOneWidget);
    expect(find.text('Cuentas'), findsNothing);
    expect(find.text('Semana'), findsNothing);

    // Al tocarla se expande con todas las secciones y vistas.
    await tester.tap(find.byKey(const Key('hostel_nav_island_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hostel_nav_island_abierta')), findsOneWidget);
    expect(find.text('Cuentas'), findsOneWidget);
    expect(find.text('Grupos'), findsOneWidget);
    expect(find.text('Actual'), findsOneWidget);
    expect(find.text('Semana'), findsOneWidget);
    expect(find.text('Mes'), findsOneWidget);

    // Elegir una vista actualiza el estado, colapsa y resume la vista.
    await tester.tap(find.byKey(const Key('hostel_nav_island_vista_semana')));
    await tester.pumpAndSettle();
    expect(vista, HostelVista.semana);
    expect(abierto, isFalse);
    expect(
        find.byKey(const Key('hostel_nav_island_colapsada')), findsOneWidget);
    expect(find.text('Habitaciones · Semana'), findsOneWidget);

    // Al cambiar a Cuentas ya no se ofrecen las vistas de habitaciones.
    await tester.tap(find.byKey(const Key('hostel_nav_island_toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hostel_nav_island_seccion_1')));
    await tester.pumpAndSettle();
    expect(seccion, 1);
    expect(abierto, isFalse);
    expect(find.text('Cuentas'), findsOneWidget);

    await tester.tap(find.byKey(const Key('hostel_nav_island_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Actual'), findsNothing);
    expect(find.text('Semana'), findsNothing);
    expect(find.text('Mes'), findsNothing);

    // El chevrón también colapsa la isla.
    await tester.tap(find.byKey(const Key('hostel_nav_island_cerrar')));
    await tester.pumpAndSettle();
    expect(abierto, isFalse);
    expect(find.byKey(const Key('hostel_nav_island_abierta')), findsNothing);
  });

  testWidgets('abierta, tocar fuera la cierra sin activar el fondo',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var abierto = false;
    var toquesFondo = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Stack(
              children: [
                Positioned(
                  top: 400,
                  left: 100,
                  child: FilledButton(
                    key: const Key('boton_fondo'),
                    onPressed: () {
                      if (abierto) return;
                      toquesFondo++;
                    },
                    child: const Text('Fondo'),
                  ),
                ),
                HostelNavIslandOverlay(
                  abierto: abierto,
                  top: 8,
                  seccion: 0,
                  vista: HostelVista.actual,
                  onToggle: () => setState(() => abierto = !abierto),
                  onClose: () => setState(() => abierto = false),
                  onSeccionChanged: (_) {},
                  onVistaChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('hostel_nav_island_toggle')));
    await tester.pumpAndSettle();
    expect(abierto, isTrue);

    // La barrera de la isla captura el toque fuera y la cierra.
    await tester.tapAt(const Offset(160, 420));
    await tester.pumpAndSettle();
    expect(abierto, isFalse);
    expect(toquesFondo, 0);
    expect(
        find.byKey(const Key('hostel_nav_island_colapsada')), findsOneWidget);

    // Ya cerrada, el botón de fondo responde normalmente.
    await tester.tap(find.byKey(const Key('boton_fondo')));
    await tester.pump();
    expect(toquesFondo, 1);
  });
}
