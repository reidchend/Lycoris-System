import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/pago_multi_form.dart';

void main() {
  testWidgets('el grid abre el formulario y acumula cobros de varios métodos',
      (tester) async {
    tester.view.physicalSize = const Size(900, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final lineas = <LineaPago>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: PagoMultiForm(
                metodos: MetodoPago.catalogo,
                total: 25,
                tasa: 36.5,
                onLineasChanged: (value) {
                  lineas
                    ..clear()
                    ..addAll(value);
                },
              ),
            ),
          ),
        ),
      ),
    );

    // Primera vista: las tarjetas de todos los métodos, sin formulario.
    expect(find.text('Efectivo \$'), findsOneWidget);
    expect(find.text('Pago Móvil Bs'), findsOneWidget);
    expect(find.text('Cobrar con Efectivo \$'), findsNothing);

    await tester.tap(find.text('Efectivo \$'));
    await tester.pumpAndSettle();
    expect(find.text('Cobrar con Efectivo \$'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '10');
    await tester.pump();
    await tester.tap(find.text('Agregar cobro'));
    await tester.pumpAndSettle();

    expect(lineas, hasLength(1));
    expect(lineas.single.metodo, MetodoPago.efectivo);
    expect(lineas.single.montoUsd, 10);
    expect(find.text('Cobros de esta operación (1)'), findsOneWidget);

    // Segundo método en bolívares: 547,50 Bs a tasa 36,50 son 15 USD.
    await tester.tap(find.text('Pago Móvil Bs'));
    await tester.pumpAndSettle();

    // La cédula del emisor aparece y va antes del banco, para que Enter
    // recorra referencia → teléfono → cédula → banco → Agregar cobro.
    final etiquetas = tester
        .widgetList<TextField>(find.byType(TextField))
        .map((c) => c.decoration?.labelText)
        .toList();
    expect(
      etiquetas,
      containsAllInOrder([
        'Número de referencia',
        'Teléfono emisor',
        'Cédula del emisor',
        'Banco emisor',
      ]),
    );

    final campos = find.byType(TextField);

    // Cadena explícita de foco: monto → referencia → teléfono → cédula →
    // banco → Agregar cobro, sin depender del acomodo en dos columnas.
    Future<void> esperarFoco(int indice) async {
      await tester.pump();
      expect(
        tester.widget<TextField>(campos.at(indice)).focusNode?.hasFocus,
        isTrue,
        reason: 'El foco debería estar en el campo $indice',
      );
    }

    await esperarFoco(0);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await esperarFoco(1);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await esperarFoco(2);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await esperarFoco(3);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await esperarFoco(4);

    await tester.enterText(campos.at(0), '547.50');
    await tester.enterText(campos.at(1), '123456');
    await tester.enterText(campos.at(2), '04141234567');
    await tester.enterText(campos.at(3), 'V-12345678');
    await tester.enterText(campos.at(4), 'Banesco');
    await tester.pump();

    // Enter en el último campo (banco) mueve el foco al botón de agregar.
    final botonAgregar = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Agregar cobro'),
    );
    await tester.tap(campos.at(4));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(botonAgregar.focusNode?.hasFocus, isTrue);

    await tester.tap(find.text('Agregar cobro'));
    await tester.pumpAndSettle();

    expect(lineas, hasLength(2));
    expect(lineas.last.metodo, MetodoPago.pagoMovilBs);
    expect(lineas.last.montoOriginal, 547.50);
    expect(lineas.last.montoUsd, closeTo(15, 0.01));
    expect(lineas.last.datos[MetodoPagoRequisito.referencia], '123456');
    expect(lineas.last.datos[MetodoPagoRequisito.cedula], 'V-12345678');
    expect(lineas.last.datos[MetodoPagoRequisito.banco], 'Banesco');
  });

  test('método leído de una BD vieja también pide la cédula del emisor', () {
    final metodo = MetodoPago.fromMap({
      'codigo': MetodoPago.pagoMovilBs,
      'nombre': 'Pago Móvil Bs',
      // Definición anterior: sin cédula y con el banco antes que el teléfono.
      'requisitos': [
        MetodoPagoRequisito.montoRecibido,
        MetodoPagoRequisito.referencia,
        MetodoPagoRequisito.banco,
      ],
      'activo': 1,
    });

    expect(
      metodo.requisitos,
      [
        MetodoPagoRequisito.montoRecibido,
        MetodoPagoRequisito.referencia,
        MetodoPagoRequisito.telefono,
        MetodoPagoRequisito.cedula,
        MetodoPagoRequisito.banco,
      ],
    );
  });
}
