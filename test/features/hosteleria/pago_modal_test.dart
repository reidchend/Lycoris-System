import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/cuenta_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_cuentas_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_db_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/dialogs/pagar_cuenta_dialog.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/pago_multi_form.dart';

/// Backend nulo: solo existe para construir los repos falsos. Ninguna prueba
/// lo usa porque los métodos que consume el modal están sobreescritos.
class _BackendFalso implements HostelDbBackend {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('$invocation');
}

/// Cuentas falsas: métodos y tasa en memoria; registra los pagos recibidos.
class _CuentasFalsas extends HostelCuentasRepository {
  _CuentasFalsas() : super(_BackendFalso());

  final pagos = <PagoCheckin>[];

  @override
  Future<List<MetodoPago>> metodosPago() async => MetodoPago.catalogo;

  @override
  Future<double> tasaCambio() async => 36.5;

  @override
  Future<String> tasaCambioActualizadaEn() async => '';

  @override
  Future<({double aplicado, double exceso, double favorUsado})> registrarPago({
    required PagoCheckin pago,
    List<int>? cuentaIds,
    int? huespedId,
    int? reservaId,
    HostelDbBackend? txExistente,
  }) async {
    pagos.add(pago);
    return (aplicado: 25.0, exceso: 0.0, favorUsado: 0.0);
  }
}

class _RepoFalso extends HosteleriaRepository {
  _RepoFalso() : super(_BackendFalso());

  final cuentasFalsas = _CuentasFalsas();

  @override
  HostelCuentasRepository get cuentas => cuentasFalsas;
}

_CuentaItemPair _deudaDePrueba() {
  final deuda = CuentaItem(
    id: 1,
    huespedId: 5,
    tipo: CuentaTipo.deuda,
    descripcion: 'Habitación 07 · Noche',
    monto: 25,
    estado: CuentaEstado.pendiente,
    creadoEn: DateTime(2026, 12, 20),
  );
  final resumen = CuentaResumen(
    huespedId: 5,
    nombre: 'Luis Rojas',
    documento: 'V-99887766',
    deuda: 25,
    favor: 0,
    cuentas: [deuda],
  );
  return (cuenta: deuda, resumen: resumen);
}

typedef _CuentaItemPair = ({CuentaItem cuenta, CuentaResumen resumen});

void main() {
  testWidgets('el banco emisor es opcional al agregar un cobro en Bs',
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

    await tester.tap(find.text('Pago Móvil Bs'));
    await tester.pumpAndSettle();

    // El banco emisor aparece marcado como opcional.
    expect(find.text('Opcional'), findsOneWidget);

    // Se llenan referencia, teléfono y cédula, pero el banco emisor queda
    // vacío (es opcional).
    final campos = find.byType(TextField);
    await tester.enterText(campos.at(0), '547.50');
    await tester.enterText(campos.at(1), '123456');
    await tester.enterText(campos.at(2), '04141234567');
    await tester.enterText(campos.at(3), 'V-12345678');
    await tester.pump();
    await tester.tap(find.text('Agregar cobro'));
    await tester.pumpAndSettle();

    // Sin banco el cobro se agrega igual, sin error ni dato de banco.
    expect(find.textContaining('Complete'), findsNothing);
    expect(lineas, hasLength(1));
    expect(lineas.single.metodo, MetodoPago.pagoMovilBs);
    expect(
      lineas.single.datos.containsKey(MetodoPagoRequisito.banco),
      isFalse,
    );
  });

  testWidgets(
      'el modal de pago abre en dos columnas y deshabilita Confirmar pago '
      'sin cobros', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final repo = _RepoFalso();
    final (:cuenta, :resumen) = _deudaDePrueba();

    final resultado = Completer<bool?>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                key: const Key('abrir_modal'),
                onPressed: () async {
                  final ok = await showPagarCuentasDialog(
                    context,
                    repo: repo,
                    cuentas: [cuenta],
                    resumen: resumen,
                  );
                  if (!resultado.isCompleted) resultado.complete(ok);
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('abrir_modal')));
    await tester.pumpAndSettle();

    // Pantalla ancha: deudas a la izquierda y cobro a la derecha.
    expect(find.byKey(const Key('pagar_cuenta_col_deudas')), findsOneWidget);
    expect(find.byKey(const Key('pagar_cuenta_col_cobro')), findsOneWidget);

    // El modal conserva su alto al abrir un método, llenarlo y volver al grid.
    final altoInicial = tester.getSize(find.byType(AlertDialog)).height;

    // Sin cobros agregados el botón está deshabilitado y avisa por qué.
    final botonSinCobro = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Confirmar pago'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(botonSinCobro.onPressed, isNull);

    // Se agrega un cobro de efectivo por el total (25).
    await tester.tap(find.text('Efectivo \$'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AlertDialog)).height, altoInicial);
    await tester.enterText(find.byType(TextField).first, '25');
    await tester.pump();
    await tester.tap(find.text('Agregar cobro'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AlertDialog)).height, altoInicial);

    final botonConCobro = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Confirmar pago'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(botonConCobro.onPressed, isNotNull);

    // Confirmar registra el pago por el total, aplicado a la deuda elegida.
    await tester.tap(find.text('Confirmar pago'));
    await tester.pumpAndSettle();
    expect(await resultado.future, isTrue);
    expect(repo.cuentasFalsas.pagos, hasLength(1));
    expect(repo.cuentasFalsas.pagos.single.montoTotal, closeTo(25, 0.01));
    expect(repo.cuentasFalsas.pagos.single.cuentaIds, [1]);

    // Deja terminar la animación del snackbar para no dejar timers vivos.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('en pantalla estrecha el modal usa una sola columna',
      (tester) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final repo = _RepoFalso();
    final (:cuenta, :resumen) = _deudaDePrueba();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                key: const Key('abrir_modal'),
                onPressed: () => showPagarCuentasDialog(
                  context,
                  repo: repo,
                  cuentas: [cuenta],
                  resumen: resumen,
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('abrir_modal')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();

    // Ventana angosta: paneles apilados (una columna).
    expect(find.text('Confirmar pago'), findsOneWidget);
  });
}
