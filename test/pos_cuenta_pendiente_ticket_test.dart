import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/data/postgres_service.dart';
import 'package:control_entradas_salidas/core/data/sql_session.dart';
import 'package:control_entradas_salidas/core/models/categoria.dart';
import 'package:control_entradas_salidas/core/models/pos_models.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_comanda_models.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_providers.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_repository.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_session.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_ventas_repository.dart';
import 'package:control_entradas_salidas/features/pos/data/ticket_settings.dart';
import 'package:control_entradas_salidas/features/pos/presentation/comanda_screen.dart';

class _DummySession implements SqlSession {
  @override
  Future<SqlResult> execute(String sql, {List<Object?>? parameters}) {
    throw UnimplementedError();
  }

  @override
  Future<T> runTx<T>(Future<T> Function(SqlSession tx) action) {
    throw UnimplementedError();
  }
}

PostgresService _dummyDb() => PostgresService(_DummySession());

class _FakePosRepo extends PosRepository {
  _FakePosRepo({this.categoriasPlatos = const []}) : super(_dummyDb());

  final List<PosPlatoCategoria> categoriasPlatos;

  @override
  Future<double> getTasaCambio() async => 950.0;

  @override
  Future<String> getTasaCambioFecha() async => '29/12/2026';

  @override
  Future<List<Categoria>> getCategoriasPos() async => [];

  @override
  Future<List<PosPlatoCategoria>> getPlatosCategorias(
          {bool soloActivas = false}) async =>
      categoriasPlatos;

  @override
  Future<List<PosPlatoCategoria>> getSubcategorias({
    int? categoriaPadreId,
    int? posCategoriaPadreId,
    int? platoCategoriaPadreId,
  }) async =>
      [];

  @override
  Future<List<PosPlato>> getPlatos({
    bool soloActivos = false,
    int? categoriaId,
    bool? esContorno,
  }) async =>
      const [
        PosPlato(
          id: 5,
          nombre: 'Arepa',
          categoriaId: 3,
          precioVenta: 5,
          llevaContornos: false,
        ),
      ];

  @override
  Future<List<PosPlato>> getContornosActivos() async => [];

  @override
  Future<String?> getSetting(String key) async {
    if (key == kComandaHeaderNombre) return 'Posada La Prueba';
    if (key == kPrinterDevice) return 'XP-80C';
    return null;
  }
}

class _FakeVentasRepo extends PosVentasRepository {
  _FakeVentasRepo({this.comandaExistente, this.errorDejarPendiente})
      : super(_dummyDb());

  final PosComanda? comandaExistente;
  final Object? errorDejarPendiente;

  int llamadasGuardarComanda = 0;
  final List<int> comandasDejadasPendientes = [];
  final List<double> totalesDejadosPendientes = [];
  final List<List<Map<String, dynamic>>> itemsDejadosPendientes = [];
  int llamadasRegistrarVenta = 0;

  @override
  Future<PosComanda?> getComandaAbierta(
      {int? mesaId, int? habitacionId}) async {
    return comandaExistente;
  }

  @override
  Future<List<CuentaPendienteResumen>> getCuentasPendientesHabitacion(
          int habitacionId) async =>
      const [];

  @override
  Future<int> guardarComanda(
    int sesionId,
    List<Map<String, dynamic>> items,
    double total, {
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    String? habitaciones,
    void Function(String aviso)? onAviso,
  }) async {
    llamadasGuardarComanda++;
    return 88;
  }

  @override
  Future<int> dejarComoCuentaPendiente({
    required int comandaId,
    required int habitacionId,
    required int sesionId,
    required int usuarioId,
    required List<Map<String, dynamic>> items,
    required double total,
  }) async {
    comandasDejadasPendientes.add(comandaId);
    totalesDejadosPendientes.add(total);
    itemsDejadosPendientes.add(items);
    if (errorDejarPendiente != null) throw errorDejarPendiente!;
    return 501;
  }

  @override
  Future<int> siguienteCorrelativo() async => 128;

  @override
  Future<int> registrarVenta(
    int correlativo,
    double total,
    List<Map<String, dynamic>> items, {
    int? comandaId,
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    int? sesionId,
    int? ventaAnulaId,
    double? tasaBs,
  }) async {
    llamadasRegistrarVenta++;
    return 1;
  }
}

PosComanda _comandaGuardada(List<ComandaItem> items) => PosComanda(
      id: 42,
      habitacionId: 14,
      itemsJson: ComandaItem.listToJson(items),
      total: items.fold<double>(0, (s, i) => s + i.subtotal),
    );

Future<void> _esperar(WidgetTester tester, bool Function() condicion) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (condicion()) {
      // Deja terminar la animación de entrada del SnackBar sin llegar a los
      // 4s en que expira el primero.
      await tester.pump(const Duration(milliseconds: 400));
      return;
    }
  }
  fail('Tiempo de espera agotado esperando condición del test');
}

Future<void> _pumpComanda(
  WidgetTester tester, {
  required _FakeVentasRepo ventas,
  required List<List<int>> trabajosImpresora,
  required void Function() onBack,
  bool fallaImpresora = false,
  List<PosPlatoCategoria> categoriasPlatos = const [],
}) async {
  tester.view.physicalSize = const Size(1800, 1100);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        posRepoProvider.overrideWith((ref) => _FakePosRepo(
              categoriasPlatos: categoriasPlatos,
            )),
        posVentasRepoProvider.overrideWith((ref) => ventas),
      ],
      child: MaterialApp(
        home: ComandaScreen(
          sesion: const PosSesionActiva(
            usuario: Usuario(id: 1, nombre: 'Mesonero Uno'),
            sesionId: 10,
          ),
          habitacion: const Habitacion(
            id: 14,
            numero: '05',
            tipo: 'Matrimonial',
            piso: '1',
          ),
          onBack: onBack,
          onLogout: () {},
          esImpresionNativaOverride: () => true,
          imprimirNativoOverride: (dev, bytes) async {
            if (fallaImpresora) throw Exception('Sin papel');
            trabajosImpresora.add(bytes);
          },
        ),
      ),
    ),
  );
  // Avanza 1s de reloj falso para que terminen las animaciones PopIn iniciales
  // sin depender de pumpAndSettle (que espera animaciones de snackbars).
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tocarCuentaPendiente(WidgetTester tester) async {
  final boton = find.widgetWithText(FilledButton, 'Cuenta pendiente');
  expect(boton, findsOneWidget);
  await tester.ensureVisible(boton);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(boton);
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  const habLabel = 'Hab.: Matrimonial 05 - Piso 1';

  testWidgets(
      'dejar cuenta pendiente imprime el ticket PARA COCINA con la habitación real',
      (tester) async {
    final ventas = _FakeVentasRepo(
      comandaExistente: _comandaGuardada([
        ComandaItem(
            id: 1, tipo: 'plato', nombre: 'Pabellón', precio: 10, cantidad: 2),
        ComandaItem(
            id: 2, tipo: 'producto', nombre: 'Jugo', precio: 3, cantidad: 1),
      ]),
    );
    final trabajos = <List<int>>[];
    var backs = 0;

    await _pumpComanda(
      tester,
      ventas: ventas,
      trabajosImpresora: trabajos,
      onBack: () => backs++,
    );

    await _tocarCuentaPendiente(tester);
    await _esperar(tester, () => backs == 1 && trabajos.length == 1);

    expect(ventas.llamadasGuardarComanda, 0);
    expect(ventas.comandasDejadasPendientes, [42]);
    expect(ventas.totalesDejadosPendientes, [23.0]);
    expect(ventas.llamadasRegistrarVenta, 0);
    expect(trabajos, hasLength(1));

    final texto = String.fromCharCodes(trabajos.single);
    expect(texto, contains('PARA COCINA'));
    expect(texto, contains(habLabel));
    expect(texto, isNot(contains('Hab 14')));
    expect(texto, contains('Pabellón'));
    expect(texto, contains('Jugo'));

    expect(find.textContaining('Cuenta pendiente creada (ID 501)'), findsWidgets);
  });

  testWidgets(
      'cuenta pendiente en comanda aún no guardada guarda primero e imprime con el nuevo comandaId',
      (tester) async {
    final ventas = _FakeVentasRepo(comandaExistente: null);
    final trabajos = <List<int>>[];
    var backs = 0;

    await _pumpComanda(
      tester,
      ventas: ventas,
      trabajosImpresora: trabajos,
      onBack: () => backs++,
      categoriasPlatos: const [
        PosPlatoCategoria(id: 3, nombre: 'DESAYUNOS'),
      ],
    );

    await tester.tap(find.text('DESAYUNOS'));
    // CatalogoCard muestra el nombre en mayúsculas; al agregarlo al panel de
    // la comanda aparece con su formato original ('Arepa').
    await _esperar(tester, () => find.text('AREPA').evaluate().isNotEmpty);
    await tester.tap(find.text('AREPA'));
    await _esperar(tester, () => find.text('Arepa').evaluate().isNotEmpty);

    await _tocarCuentaPendiente(tester);
    await _esperar(tester, () => backs == 1 && trabajos.length == 1);

    expect(ventas.llamadasGuardarComanda, 1);
    expect(ventas.comandasDejadasPendientes, [88]);
    expect(ventas.totalesDejadosPendientes, [5.0]);
    final texto = String.fromCharCodes(trabajos.single);
    expect(texto, contains('PARA COCINA'));
    expect(texto, contains(habLabel));
    expect(texto, contains('Arepa'));
  });

  testWidgets(
      'si falla la impresora en cuenta pendiente NO duplica la deuda ni dice error al dejar cuenta pendiente',
      (tester) async {
    final ventas = _FakeVentasRepo(
      comandaExistente: _comandaGuardada([
        ComandaItem(
            id: 1, tipo: 'plato', nombre: 'Pabellón', precio: 10, cantidad: 1),
      ]),
    );
    final trabajos = <List<int>>[];
    var backs = 0;

    await _pumpComanda(
      tester,
      ventas: ventas,
      trabajosImpresora: trabajos,
      onBack: () => backs++,
      fallaImpresora: true,
    );

    await _tocarCuentaPendiente(tester);
    await _esperar(tester, () => backs == 1);

    expect(ventas.comandasDejadasPendientes, [42], reason: 'Se llama 1 sola vez');
    expect(trabajos, isEmpty, reason: 'La impresora falló, no hay trabajo');
    expect(find.textContaining('Cuenta pendiente CREADA (ID 501)'), findsOneWidget);
    expect(
      find.textContaining('pero no se pudo imprimir el ticket'),
      findsOneWidget,
    );
    expect(find.textContaining('Error al dejar cuenta pendiente'), findsNothing);
    expect(find.textContaining('Error de impresión:'), findsNothing);
  });

  testWidgets(
      'si falla la creación de cuenta pendiente NO imprime ticket ni sale de la comanda',
      (tester) async {
    final ventas = _FakeVentasRepo(
      comandaExistente: _comandaGuardada([
        ComandaItem(
            id: 1, tipo: 'plato', nombre: 'Pabellón', precio: 10, cantidad: 1),
      ]),
      errorDejarPendiente: Exception('La habitación 05 no tiene una reserva ocupada.'),
    );
    final trabajos = <List<int>>[];
    var backs = 0;

    await _pumpComanda(
      tester,
      ventas: ventas,
      trabajosImpresora: trabajos,
      onBack: () => backs++,
    );

    await _tocarCuentaPendiente(tester);
    await _esperar(
      tester,
      () => find
          .textContaining('Error al dejar cuenta pendiente')
          .evaluate()
          .isNotEmpty,
    );

    expect(trabajos, isEmpty);
    expect(backs, 0);
    expect(ventas.llamadasRegistrarVenta, 0);
  });

  testWidgets(
      'no vuelve a enviar a cocina ítems de tipo cuenta_pendiente ya integrados',
      (tester) async {
    final ventas = _FakeVentasRepo(
      comandaExistente: _comandaGuardada([
        ComandaItem(
            id: 1, tipo: 'plato', nombre: 'Pabellón', precio: 10, cantidad: 1),
        ComandaItem(
          id: 900,
          tipo: 'cuenta_pendiente',
          nombre: 'Deuda previa integrada',
          precio: 15,
          cantidad: 1,
        ),
      ]),
    );
    final trabajos = <List<int>>[];
    var backs = 0;

    await _pumpComanda(
      tester,
      ventas: ventas,
      trabajosImpresora: trabajos,
      onBack: () => backs++,
    );

    await _tocarCuentaPendiente(tester);
    await _esperar(tester, () => backs == 1 && trabajos.length == 1);

    expect(ventas.totalesDejadosPendientes, [10.0]);
    expect(ventas.itemsDejadosPendientes.single, hasLength(1));
    final texto = String.fromCharCodes(trabajos.single);
    expect(texto, contains('Pabellón'));
    expect(texto, isNot(contains('Deuda previa integrada')));
  });
}
