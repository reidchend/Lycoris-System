import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/data/postgres_service.dart';
import 'package:control_entradas_salidas/core/data/sql_session.dart';
import 'package:control_entradas_salidas/core/models/pos_models.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_comanda_models.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_providers.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_repository.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_session.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_ticket_service.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_ventas_repository.dart';
import 'package:control_entradas_salidas/features/pos/data/ticket_settings.dart';
import 'package:control_entradas_salidas/features/pos/data/ticket_ubicacion_labels.dart';
import 'package:control_entradas_salidas/features/pos/presentation/pos_home_screen.dart';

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

class _FakeVentasRepo extends PosVentasRepository {
  _FakeVentasRepo(this.comandas, {this.resultadoMarcar = true})
      : super(_dummyDb());

  final Map<int, PosComanda> comandas;
  final bool resultadoMarcar;
  final List<int> marcadasIds = [];
  int llamadasSiguienteCorrelativo = 0;

  @override
  Future<PosComanda?> getComanda(int id) async => comandas[id];

  @override
  Future<int> siguienteCorrelativo() async {
    llamadasSiguienteCorrelativo++;
    return 128;
  }

  @override
  Future<bool> marcarComandaImpresa(int comandaId) async {
    marcadasIds.add(comandaId);
    return resultadoMarcar;
  }
}

class _FakePosRepo extends PosRepository {
  _FakePosRepo({this.mesas = const {}, this.habitaciones = const {}})
      : super(_dummyDb());

  final Map<int, PosMesa> mesas;
  final Map<int, Habitacion> habitaciones;

  @override
  Future<PosMesa?> getMesaById(int mesaId) async => mesas[mesaId];

  @override
  Future<Habitacion?> getHabitacionById(int habId) async => habitaciones[habId];

  @override
  Future<String?> getSetting(String key) async {
    if (key == kComandaHeaderNombre) return 'Posada La Prueba';
    if (key == kPrinterDevice) return 'XP-80C';
    return null;
  }
}

PosComanda _comanda(
  int id, {
  int? mesaId,
  int? habitacionId,
  String? habitaciones,
  List<ComandaItem>? items,
}) {
  final lista = items ??
      [
        ComandaItem(id: 1, tipo: 'plato', nombre: 'Pabellón', precio: 10, cantidad: 2),
        ComandaItem(
          id: 2,
          tipo: 'producto',
          nombre: 'Jugo',
          precio: 3,
          cantidad: 1,
          contornos: [(id: 9, nombre: 'Hielo extra', cantidad: 2)],
        ),
      ];
  return PosComanda(
    id: id,
    mesaId: mesaId,
    habitacionId: habitacionId,
    habitaciones: habitaciones,
    total: lista.fold<double>(0, (s, i) => s + i.subtotal),
    itemsJson: ComandaItem.listToJson(lista),
  );
}

void main() {
  group('Etiquetas de ubicación del ticket', () {
    test('habitación usa el número real (no el id interno) con tipo y piso', () {
      const h = Habitacion(
        id: 14,
        numero: '05',
        tipo: 'Matrimonial',
        piso: '1',
      );
      expect(
        habitacionTicketLabel(habitacion: h),
        'Matrimonial 05 - Piso 1',
      );
      expect(habitacionTicketLabel(habitacion: h), isNot(contains('14')));
    });

    test('habitacionesTexto con habitaciones reales tiene prioridad y Particular no', () {
      expect(
        habitacionTicketLabel(habitacionesTexto: '101, 103'),
        '101, 103',
      );
      expect(
        habitacionTicketLabel(habitacionesTexto: 'Particular'),
        isEmpty,
      );
      // Si la comanda es de mesa marcada Particular pero tiene habitacionId,
      // igual cae al objeto habitacion.
      const h = Habitacion(id: 20, numero: '12');
      expect(
        habitacionTicketLabel(habitacionesTexto: 'Particular', habitacion: h),
        '12',
      );
    });

    test('mesaTicketLabel resuelve numero y nombre sin redundancia', () {
      const m1 = PosMesa(id: 7, numero: '3', nombre: 'Terraza');
      expect(mesaTicketLabel(m1), '3 - Terraza');

      const m2 = PosMesa(id: 8, numero: '5', nombre: 'Mesa 5');
      expect(mesaTicketLabel(m2), '5');

      expect(mesaTicketLabel(null, mesaIdFallback: 9), '9');
      expect(mesaTicketLabel(null), isEmpty);
    });
  });

  group('PosTicketService.imprimirComanda (impresora nativa simulada)', () {
    test('asigna el número de habitación real y marca En cocina', () async {
      final ventas = _FakeVentasRepo({
        42: _comanda(42, habitacionId: 14),
      });
      final pos = _FakePosRepo(
        habitaciones: {
          14: const Habitacion(
            id: 14,
            numero: '05',
            tipo: 'Matrimonial',
            piso: '1',
          ),
        },
      );

      List<int>? bytesEnviados;
      String? impresoraUsada;
      final service = PosTicketService(
        ventas,
        pos,
        esNativo: () => true,
        imprimirNativo: (dev, bytes) async {
          impresoraUsada = dev;
          bytesEnviados = bytes;
        },
      );

      final r = await service.imprimirComanda(
        comandaId: 42,
        tasa: 950,
        cajeroNombre: 'María',
      );

      expect(r.impreso, isTrue);
      expect(r.marcadaEnCocina, isTrue);
      expect(r.error, isNull);
      expect(impresoraUsada, 'XP-80C');
      expect(ventas.marcadasIds, [42]);
      expect(ventas.llamadasSiguienteCorrelativo, 1);

      final texto = String.fromCharCodes(bytesEnviados!);
      expect(texto, contains('PARA COCINA'));
      expect(texto, isNot(contains('COPIA CLIENTE')));
      expect(texto, contains('Hab.: Matrimonial 05 - Piso 1'));
      expect(texto, isNot(contains('Hab.: Hab 14')));
      expect(texto, isNot(contains('Hab 14')));
      expect(texto, isNot(contains('Mesa:')));
      expect(texto, isNot(contains('Cliente:')));
    });

    test('comanda de mesa Particular imprime Mesa con su número/nombre y sin Hab.', () async {
      final ventas = _FakeVentasRepo({
        43: _comanda(43, mesaId: 7, habitaciones: 'Particular'),
      });
      final pos = _FakePosRepo(
        mesas: {7: const PosMesa(id: 7, numero: '3', nombre: 'Terraza')},
      );
      List<int>? bytesEnviados;
      final service = PosTicketService(
        ventas,
        pos,
        esNativo: () => true,
        imprimirNativo: (dev, b) async => bytesEnviados = b,
      );

      final r = await service.imprimirComanda(comandaId: 43, cajeroNombre: 'Ana');

      expect(r.impreso, isTrue);
      expect(r.marcadaEnCocina, isTrue);
      final texto = String.fromCharCodes(bytesEnviados!);
      expect(texto, contains('Mesa: 3 - Terraza'));
      expect(texto, isNot(contains('Hab.:')));
      expect(texto, isNot(contains('Particular')));
    });

    test('comanda de mesa con habitaciones asignadas imprime esa lista en Hab.', () async {
      final ventas = _FakeVentasRepo({
        44: _comanda(44, mesaId: 7, habitaciones: '101, 103'),
      });
      final pos = _FakePosRepo(
        mesas: {7: const PosMesa(id: 7, numero: '3')},
      );
      List<int>? bytesEnviados;
      final service = PosTicketService(
        ventas,
        pos,
        esNativo: () => true,
        imprimirNativo: (dev, b) async => bytesEnviados = b,
      );

      await service.imprimirComanda(comandaId: 44, cajeroNombre: 'Ana');
      final texto = String.fromCharCodes(bytesEnviados!);
      expect(texto, contains('Mesa: 3'));
      expect(texto, contains('Hab.: 101, 103'));
    });

    test('si falla la impresora NO marca En cocina y devuelve el error', () async {
      final ventas = _FakeVentasRepo({
        45: _comanda(45, habitacionId: 14),
      });
      final service = PosTicketService(
        ventas,
        _FakePosRepo(),
        esNativo: () => true,
        imprimirNativo: (dev, b) async => throw Exception('Sin papel'),
      );

      final r = await service.imprimirComanda(comandaId: 45, cajeroNombre: 'Ana');

      expect(r.impreso, isFalse);
      expect(r.marcadaEnCocina, isFalse);
      expect(r.error, contains('Error de impresión'));
      expect(r.error, contains('Sin papel'));
      expect(ventas.marcadasIds, isEmpty);
    });

    test('si falta columna impresa_en reporta impreso pero marcadaEnCocina=false', () async {
      final ventas = _FakeVentasRepo({
        46: _comanda(46, habitacionId: 14),
      }, resultadoMarcar: false);
      final service = PosTicketService(
        ventas,
        _FakePosRepo(habitaciones: {
          14: const Habitacion(id: 14, numero: '05'),
        }),
        esNativo: () => true,
        imprimirNativo: (dev, b) async {},
      );

      final r = await service.imprimirComanda(comandaId: 46, cajeroNombre: 'Ana');

      expect(r.impreso, isTrue);
      expect(r.marcadaEnCocina, isFalse);
      expect(ventas.marcadasIds, [46]);
    });

    test('comanda ya cerrada/inexistente no imprime ni marca y avisa', () async {
      final ventas = _FakeVentasRepo({});
      var llamoImpresora = false;
      final service = PosTicketService(
        ventas,
        _FakePosRepo(),
        esNativo: () => true,
        imprimirNativo: (dev, b) async => llamoImpresora = true,
      );

      final r = await service.imprimirComanda(comandaId: 999, cajeroNombre: 'Ana');

      expect(r.impreso, isFalse);
      expect(r.marcadaEnCocina, isFalse);
      expect(r.error, isNotNull);
      expect(llamoImpresora, isFalse);
      expect(ventas.marcadasIds, isEmpty);
    });
  });

  group('PosTicketService.imprimirComanda (web / vista previa)', () {
    test('web confirma impresión: marca En cocina y pasa Hab. real en lineas', () async {
      final ventas = _FakeVentasRepo({
        50: _comanda(50, habitacionId: 20),
      });
      final service = PosTicketService(
        ventas,
        _FakePosRepo(
          habitaciones: {20: const Habitacion(id: 20, numero: '12')},
        ),
        esNativo: () => false,
        esWeb: () => true,
      );

      List<String>? lineasVistas;
      final r = await service.imprimirComanda(
        comandaId: 50,
        cajeroNombre: 'Luis',
        imprimirWeb: (lineas) async {
          lineasVistas = lineas;
          return true;
        },
      );

      expect(r.impreso, isTrue);
      expect(r.marcadaEnCocina, isTrue);
      expect(ventas.marcadasIds, [50]);
      expect(lineasVistas!.any((l) => l.contains('Hab.: 12')), isTrue);
      expect(lineasVistas!.any((l) => l.contains('COCINA - PARA COCINA')), isTrue);
    });

    test('Android nativo (no web) no marca En cocina aunque confirme preview', () async {
      final ventas = _FakeVentasRepo({
        51: _comanda(51, habitacionId: 20),
      });
      final service = PosTicketService(
        ventas,
        _FakePosRepo(),
        esNativo: () => false,
        esWeb: () => false,
      );

      final r = await service.imprimirComanda(
        comandaId: 51,
        cajeroNombre: 'Luis',
        imprimirWeb: (lineas) async => true,
      );

      expect(r.impreso, isFalse);
      expect(r.marcadaEnCocina, isFalse);
      expect(r.error, isNull);
      expect(ventas.marcadasIds, isEmpty);
    });

    test('cancelar preview web no marca ni lanza error', () async {
      final ventas = _FakeVentasRepo({
        52: _comanda(52, habitacionId: 20),
      });
      final service = PosTicketService(
        ventas,
        _FakePosRepo(),
        esNativo: () => false,
        esWeb: () => true,
      );

      final r = await service.imprimirComanda(
        comandaId: 52,
        cajeroNombre: 'Luis',
        imprimirWeb: (lineas) async => false,
      );

      expect(r.impreso, isFalse);
      expect(r.marcadaEnCocina, isFalse);
      expect(r.error, isNull);
      expect(ventas.marcadasIds, isEmpty);
    });
  });

  group('PosHomeScreen botón Imprimir del panel de comandas activas', () {
    testWidgets('el botón de la fila invoca onImprimirComanda con el comandaId',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final impresas = <int>[];
      final ahora = DateTime(2026, 12, 29, 20, 0);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            comandasActivasProvider.overrideWith((ref) async => [
                  (
                    comandaId: 77,
                    etiqueta: 'Hab 05',
                    total: 23.0,
                    items: 3,
                    mesaId: null,
                    habitacionId: 14,
                    impresaEn: null,
                    updatedAt: ahora,
                  ),
                ]),
            mesasOcupadasProvider.overrideWith((ref) async => <int>{}),
            habitacionesOcupadasProvider.overrideWith((ref) async => {14}),
            tasaCambioProvider.overrideWith((ref) async => 950.0),
            ventasSesionActualProvider.overrideWith((ref) async => null),
            menuWebNuevosCountProvider.overrideWith((ref) async => 0),
          ],
          child: MaterialApp(
            home: PosHomeScreen(
              sesion: const PosSesionActiva(
                usuario: Usuario(id: 1, nombre: 'Cajero Test'),
                sesionId: 1,
              ),
              onMesas: () {},
              onHabitaciones: () {},
              onVentas: () {},
              onConfig: () {},
              onLogout: () {},
              onAbrirComanda: (_, __) {},
              onImprimirComanda: impresas.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Imprimir ticket'), findsOneWidget);
      await tester.tap(find.byTooltip('Imprimir ticket'));
      await tester.pump();

      expect(impresas, [77]);
    });
  });
}
