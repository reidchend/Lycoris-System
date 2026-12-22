import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/dialog_cerrar_x.dart';

void main() {
  testWidgets('DialogoConCerrarX centra el modal y ancla la X a su esquina',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var cerrados = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => DialogoConCerrarX(
                    onCerrar: () => cerrados++,
                    child: const AlertDialog(
                      title: Text('Título'),
                      content: SizedBox(width: 360, height: 120),
                    ),
                  ),
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    final dialog = tester.getRect(find.byType(AlertDialog));
    expect(dialog.center.dx, closeTo(600, 2));
    expect(dialog.center.dy, closeTo(400, 2));

    final x = tester.getRect(find.byIcon(Icons.close));
    expect(x.right, closeTo(dialog.right + 14, 30));
    expect(x.top, closeTo(dialog.top - 14, 30));

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(cerrados, 1);
  });

  testWidgets('DialogoConCerrarX centra también modales anchos sin salirse',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => DialogoConCerrarX(
                    onCerrar: () {},
                    child: const AlertDialog(
                      title: Text('Modal ancho'),
                      content: SizedBox(width: 1040, height: 180),
                    ),
                  ),
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    final dialog = tester.getRect(find.byType(AlertDialog));
    expect(dialog.center.dx, closeTo(700, 2));
    expect(dialog.center.dy, closeTo(450, 2));
    expect(dialog.left, greaterThanOrEqualTo(0));
    expect(dialog.right, lessThanOrEqualTo(1400));

    final x = tester.getRect(find.byIcon(Icons.close));
    expect(x.right, closeTo(dialog.right + 14, 30));
    expect(x.left, greaterThan(0));
    expect(x.top, greaterThan(0));
  });
}
