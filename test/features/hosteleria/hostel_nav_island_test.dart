import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/hostel_nav_island.dart';

void main() {
  Widget construirApp({
    required bool Function() estaAbierto,
    required int Function() getSeccion,
    required ValueChanged<bool> setAbierto,
    required ValueChanged<int> setSeccion,
    Widget? fondo,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => Stack(
            children: [
              if (fondo != null) fondo,
              HostelNavIslandOverlay(
                abierto: estaAbierto(),
                top: 8,
                seccion: getSeccion(),
                onToggle: () => setState(() => setAbierto(!estaAbierto())),
                onClose: () => setState(() => setAbierto(false)),
                onSeccionChanged: (i) => setState(() {
                  setSeccion(i);
                  setAbierto(false);
                }),
                onHoverEnter: () {
                  if (!estaAbierto()) setState(() => setAbierto(true));
                },
                onHoverExit: () {
                  if (estaAbierto()) setState(() => setAbierto(false));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('la isla se abre, muestra secciones y se cierra al elegir',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var abierto = false;
    var seccion = 0;

    await tester.pumpWidget(
      construirApp(
        estaAbierto: () => abierto,
        getSeccion: () => seccion,
        setAbierto: (v) => abierto = v,
        setSeccion: (v) => seccion = v,
      ),
    );

    // Colapsada: solo se ve el resumen de la sección activa.
    expect(
        find.byKey(const Key('hostel_nav_island_colapsada')), findsOneWidget);
    expect(find.byKey(const Key('hostel_nav_island_abierta')), findsNothing);
    expect(find.text('Habitaciones'), findsOneWidget);
    expect(find.text('Cuentas'), findsNothing);

    // Al tocarla se expande con los botones de secciones; las vistas de
    // Actual/Semana/Mes quedan fuera de la isla.
    await tester.tap(find.byKey(const Key('hostel_nav_island_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hostel_nav_island_abierta')), findsOneWidget);
    expect(find.text('Cuentas'), findsOneWidget);
    expect(find.text('Grupos'), findsOneWidget);
    expect(find.text('Actual'), findsNothing);
    expect(find.text('Semana'), findsNothing);
    expect(find.text('Mes'), findsNothing);

    // Elegir Cuentas actualiza la sección y colapsa la isla.
    await tester.tap(find.byKey(const Key('hostel_nav_island_seccion_1')));
    await tester.pumpAndSettle();
    expect(seccion, 1);
    expect(abierto, isFalse);
    expect(
        find.byKey(const Key('hostel_nav_island_colapsada')), findsOneWidget);
    expect(find.text('Cuentas'), findsOneWidget);

    // Elegir Grupos también funciona.
    await tester.tap(find.byKey(const Key('hostel_nav_island_toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hostel_nav_island_seccion_2')));
    await tester.pumpAndSettle();
    expect(seccion, 2);
    expect(find.text('Grupos'), findsOneWidget);

    // El chevrón también colapsa la isla.
    await tester.tap(find.byKey(const Key('hostel_nav_island_toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hostel_nav_island_cerrar')));
    await tester.pumpAndSettle();
    expect(abierto, isFalse);
    expect(find.byKey(const Key('hostel_nav_island_abierta')), findsNothing);
  });

  testWidgets('la isla se expande al pasar el ratón y se colapsa al salir',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var abierto = false;

    await tester.pumpWidget(
      construirApp(
        estaAbierto: () => abierto,
        getSeccion: () => 0,
        setAbierto: (v) => abierto = v,
        setSeccion: (_) {},
      ),
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(20, 600));
    addTearDown(mouse.removePointer);
    await tester.pump();

    final centroPildora =
        tester.getCenter(find.byKey(const Key('hostel_nav_island_colapsada')));
    await mouse.moveTo(centroPildora);
    await tester.pumpAndSettle();

    expect(abierto, isTrue);
    expect(find.byKey(const Key('hostel_nav_island_abierta')), findsOneWidget);
    expect(find.text('Cuentas'), findsOneWidget);

    // Al sacar el ratón de la isla vuelve a colapsarse.
    await mouse.moveTo(const Offset(20, 600));
    await tester.pumpAndSettle();
    expect(abierto, isFalse);
    expect(
        find.byKey(const Key('hostel_nav_island_colapsada')), findsOneWidget);
    expect(find.text('Cuentas'), findsNothing);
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
      construirApp(
        estaAbierto: () => abierto,
        getSeccion: () => 0,
        setAbierto: (v) => abierto = v,
        setSeccion: (_) {},
        fondo: Positioned(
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
