import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/data/postgres_service.dart';
import 'package:control_entradas_salidas/core/data/sql_session.dart';
import 'package:control_entradas_salidas/features/activos/data/activos_providers.dart';
import 'package:control_entradas_salidas/features/activos/data/activos_repository.dart';
import 'package:control_entradas_salidas/features/activos/data/ubicacion_habitacion.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/dialogs/habitacion_activos_dialog.dart';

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

/// Simula la tabla `activos` de PostgreSQL aplicando la misma regla de
/// normalización que expresa el SQL generado por `ActivosRepository`.
class _FakePostgresService extends PostgresService {
  _FakePostgresService(this.tabla) : super(_DummySession());

  final List<Map<String, dynamic>> tabla;
  final List<String> sqls = [];
  final List<List<dynamic>> paramsList = [];

  @override
  Future<List<Map<String, dynamic>>> executeSql(
    String sql, {
    List<dynamic> params = const [],
  }) async {
    sqls.add(sql);
    paramsList.add(params);

    Iterable<Map<String, dynamic>> filas = tabla;
    if (sql.contains('regexp_replace')) {
      // Filtro tolerante por número de habitación (parámetro bigint).
      final numBuscado = params.last as int;
      filas = filas.where(
        (r) => numeroCanonicoUbicacion(r['ubicacion'] as String?) == numBuscado,
      );
    } else if (sql.contains('a.ubicacion =')) {
      // Filtro exacto tradicional (panel de inventario).
      final u = params.last as String;
      filas = filas.where((r) => r['ubicacion'] == u);
    }
    return filas.toList();
  }
}

Map<String, dynamic> _filaActivo(
  int id,
  String? ubicacion, {
  String nombre = 'Televisor',
  String codigo = '',
}) =>
    {
      'id': id,
      'tipo_id': 1,
      'ubicacion': ubicacion,
      'estado': 'Activo',
      'codigo': codigo.isEmpty ? 'TV-$id' : codigo,
      'valor': 500.0,
      'fecha': '2026-01-01',
      'observaciones': null,
      'activo': true,
      'categoria_id': 1,
      'categoria_nombre': 'Electrodomésticos',
      'tipo_nombre': nombre,
      'grupo': 'TV',
      'modelo': 'LED',
    };

void main() {
  group('numeroCanonicoUbicacion', () {
    test('reconoce formatos con y sin prefijo hab, mayúsculas y ceros', () {
      for (final formato in [
        '5',
        '05',
        '005',
        'hab5',
        'hab05',
        'hab005',
        'HAB05',
        'Hab05',
        'Hab 05',
        'HAB 05',
        'hab-05',
        'hab_05',
        'habitacion 5',
        'Habitación 05',
        '  hab005  ',
      ]) {
        expect(numeroCanonicoUbicacion(formato), 5, reason: formato);
        expect(ubicacionCoincideHabitacion(formato, '05'), isTrue,
            reason: formato);
      }

      for (final formato in [
        '35',
        'hab035',
        'HAB035',
        'Hab 035',
        'HABITACIÓN 35',
      ]) {
        expect(numeroCanonicoUbicacion(formato), 35, reason: formato);
        expect(ubicacionCoincideHabitacion(formato, '35'), isTrue);
        expect(ubicacionCoincideHabitacion(formato, '05'), isFalse);
      }
    });

    test('no confunde ubicaciones generales ni textos sin habitación', () {
      for (final formato in [
        null,
        '',
        '   ',
        'hab',
        'Piso 5',
        'piso 05',
        'Almacén 5',
        'Cocina 5',
        'Recepción',
        '5B',
        'hab5b',
        'hab-',
      ]) {
        expect(numeroCanonicoUbicacion(formato), isNull, reason: '$formato');
        expect(ubicacionCoincideHabitacion(formato, '05'), isFalse,
            reason: '$formato');
      }
    });
  });

  group('ActivosRepository.getActivosConFiltros con habitacion', () {
    test('usa comparación normalizada y no exacta', () async {
      final db = _FakePostgresService([
        _filaActivo(1, 'HAB05', nombre: 'TV uno'),
        _filaActivo(2, 'hab5', nombre: 'TV dos'),
        _filaActivo(3, 'hab06', nombre: 'TV vecina'),
        _filaActivo(4, 'Piso 5', nombre: 'Ventilador pasillo'),
      ]);
      final repo = ActivosRepository(db);

      final filas = await repo.getActivosConFiltros(habitacion: '05');
      expect(filas, hasLength(2));
      expect(db.sqls.single, contains('~'));
      expect(db.sqls.single, contains('CASE'));
      expect(db.sqls.single, isNot(contains('a.ubicacion = ')));
      expect(db.paramsList.single, [5]);
    });

    test('mantiene filtro exacto de ubicacion para el panel de inventario',
        () async {
      final db = _FakePostgresService([
        _filaActivo(1, 'Almacén', nombre: 'Archivador'),
        _filaActivo(2, 'almacén', nombre: 'Estante'),
      ]);
      final repo = ActivosRepository(db);

      final filas = await repo.getActivosConFiltros(ubicacion: 'Almacén');
      expect(filas, hasLength(1));
      expect(db.sqls.single, contains('a.ubicacion ='));
      expect(db.sqls.single, isNot(contains('regexp_replace')));
      expect(db.paramsList.single, ['Almacén']);
    });
  });

  group('HabitacionActivosDialog (widget)', () {
    testWidgets('clic derecho en hab 05 encuentra hab05, hab005, HAB05, etc.',
        (tester) async {
      final db = _FakePostgresService([
        _filaActivo(1, 'hab005', nombre: 'Televisor A'),
        _filaActivo(2, 'HAB5', nombre: 'Minibar B'),
        _filaActivo(3, 'Hab 05', nombre: 'Aire acondicionado C'),
        _filaActivo(4, '5', nombre: 'Ventilador D'),
        // No deben aparecer en la habitación 5:
        _filaActivo(5, 'hab06', nombre: 'TV habitación vecina'),
        _filaActivo(6, 'Piso 5', nombre: 'Lámpara pasillo'),
        _filaActivo(7, 'Almacén 5', nombre: 'Caja fuerte depósito'),
      ]);
      final repo = ActivosRepository(db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [activosRepoProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Scaffold(
              body: HabitacionActivosDialog(numeroHabitacion: '05'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Televisor A'), findsOneWidget);
      expect(find.text('Minibar B'), findsOneWidget);
      expect(find.text('Aire acondicionado C'), findsOneWidget);
      expect(find.text('Ventilador D'), findsOneWidget);

      expect(find.text('TV habitación vecina'), findsNothing);
      expect(find.text('Lámpara pasillo'), findsNothing);
      expect(find.text('Caja fuerte depósito'), findsNothing);
      expect(find.text('Sin activos asignados a esta habitación.'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('muestra mensaje de vacío cuando la habitación no tiene activos',
        (tester) async {
      final db = _FakePostgresService([
        _filaActivo(1, 'hab05', nombre: 'Televisor A'),
      ]);
      final repo = ActivosRepository(db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [activosRepoProvider.overrideWithValue(repo)],
          child: const MaterialApp(
            home: Scaffold(
              body: HabitacionActivosDialog(numeroHabitacion: '99'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Televisor A'), findsNothing);
      expect(find.text('Sin activos asignados a esta habitación.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('avisa si el repositorio no está disponible', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [activosRepoProvider.overrideWithValue(null)],
          child: const MaterialApp(
            home: Scaffold(
              body: HabitacionActivosDialog(numeroHabitacion: '05'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Base de datos no disponible.'), findsOneWidget);
    });
  });
}
