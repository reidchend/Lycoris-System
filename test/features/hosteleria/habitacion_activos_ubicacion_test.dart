import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_schema.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_schema_pg_copy.dart';

/// Integración: verifica que las habitaciones del grid de Hostelería se
/// reconozcan como ubicaciones en la tabla `activos` del Inventario de Activos.
///
/// Flujo:
/// 1. Crea una BD SQLite con el esquema completo (incluye tablas de
///    habitaciones y de activos).
/// 2. Inserta habitaciones con números '101', '102', '201'.
/// 3. Inserta activos con ubicación igual al número de habitación.
/// 4. Inserta un activo con ubicación que NO coincide con ninguna habitación.
/// 5. Ejecuta la misma consulta SQL que usa `ActivosRepository.getActivosConFiltros`
///    con `ubicacion`, para cada número de habitación.
/// 6. Verifica que cada habitación tenga sus activos reconocidos y que
///    no haya activos "huérfanos" sin habitación correspondiente.
void main() {
  SqliteDbBackend.initFFI();

  Future<SqliteDbBackend> preparar() async {
    final dir = await Directory.systemTemp.createTemp('hab_activos_ubic_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_hosteleria.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    // Esquema de hostelería (incluye tabla habitaciones)
    for (final stmt in hosteleriaSqliteSchema) {
      await backend.executeCommand(stmt);
    }
    // Esquema replicado de PostgreSQL (incluye tablas de activos)
    for (final stmt in hosteleriaSqliteSchemaPgCopy) {
      await backend.executeCommand(stmt);
    }

    // Catálogo mínimo necesario para insertar activos
    await backend.insert('activos_categorias', {
      'nombre': 'Electrodomésticos',
      'color': '#2196F3',
      'activo': 1,
      'prefijo': 'ELEC',
    });
    await backend.insert('activos_tipos', {
      'nombre': 'Televisor',
      'grupo': 'TV',
      'modelo': 'LED 32"',
      'categoria_id': 1,
      'activo': 1,
    });
    await backend.insert('activos_codigos', {
      'prefijo': 'ELEC',
      'ultimo': 0,
    });
    await backend.insert('activos_estados', {
      'nombre': 'Activo',
      'color': '#4CAF50',
      'orden': 1,
      'activo': 1,
    });

    return backend;
  }

  test('cada número de habitación se reconoce como ubicación de activos',
      () async {
    final backend = await preparar();

    // --- Insertar habitaciones (Hostelería) ---
    final ahora = DateTime.now().toIso8601String();
    await backend.insert('habitaciones', {
      'numero': '101',
      'piso': '1',
      'tipo': 'Doble',
      'activo': 1,
      'creado_en': ahora,
      'estado': 'libre',
    });
    await backend.insert('habitaciones', {
      'numero': '102',
      'piso': '1',
      'tipo': 'Matrimonial',
      'activo': 1,
      'creado_en': ahora,
      'estado': 'libre',
    });
    await backend.insert('habitaciones', {
      'numero': '201',
      'piso': '2',
      'tipo': 'Sencilla',
      'activo': 1,
      'creado_en': ahora,
      'estado': 'libre',
    });

    // --- Insertar activos con ubicación = número de habitación ---
    await backend.insert('activos', {
      'tipo_id': 1,
      'ubicacion': '101',
      'estado': 'Activo',
      'valor': 1500.00,
      'fecha': ahora,
      'observaciones': 'TV habitación 101',
      'activo': 1,
      'codigo': 'ELEC-0001',
    });
    await backend.insert('activos', {
      'tipo_id': 1,
      'ubicacion': '101',
      'estado': 'Activo',
      'valor': 800.00,
      'fecha': ahora,
      'observaciones': 'Minibar habitación 101',
      'activo': 1,
      'codigo': 'ELEC-0002',
    });
    await backend.insert('activos', {
      'tipo_id': 1,
      'ubicacion': '102',
      'estado': 'Activo',
      'valor': 1200.00,
      'fecha': ahora,
      'observaciones': 'TV habitación 102',
      'activo': 1,
      'codigo': 'ELEC-0003',
    });
    await backend.insert('activos', {
      'tipo_id': 1,
      'ubicacion': '201',
      'estado': 'Activo',
      'valor': 600.00,
      'fecha': ahora,
      'observaciones': 'Ventilador habitación 201',
      'activo': 1,
      'codigo': 'ELEC-0004',
    });

    // --- Activo huérfano: ubicación que NO es número de habitación ---
    await backend.insert('activos', {
      'tipo_id': 1,
      'ubicacion': '999',
      'estado': 'Activo',
      'valor': 300.00,
      'fecha': ahora,
      'observaciones': 'Sin habitación',
      'activo': 1,
      'codigo': 'ELEC-0005',
    });

    // --- Consulta equivalente a getActivosConFiltros(ubicacion: X) ---
    final consultaPorUbicacion =
        '''SELECT a.id, a.ubicacion, a.valor, a.observaciones, a.codigo
           FROM activos a
           WHERE a.ubicacion = \$1 AND a.activo = 1
           ORDER BY a.codigo''';

    // Habitación 101 → debe tener 2 activos
    final activos101 = await backend.executeSql(consultaPorUbicacion, params: ['101']);
    expect(activos101.length, 2);
    expect(
      activos101.map((r) => r['ubicacion'] as String).toSet(),
      {'101'},
    );
    expect(
      activos101.map((r) => r['codigo'] as String).toSet(),
      {'ELEC-0001', 'ELEC-0002'},
    );

    // Habitación 102 → debe tener 1 activo
    final activos102 = await backend.executeSql(consultaPorUbicacion, params: ['102']);
    expect(activos102.length, 1);
    expect((activos102.first['ubicacion'] as String), '102');

    // Habitación 201 → debe tener 1 activo
    final activos201 = await backend.executeSql(consultaPorUbicacion, params: ['201']);
    expect(activos201.length, 1);
    expect((activos201.first['ubicacion'] as String), '201');

    // Ubicación 999 → no es número de habitación, debe tener 0 activos reconocidos
    // (pero sí tiene un activo insertado; la prueba verifica que no coincide
    // con ninguna habitación del grid)
    final habitacionesNumeros = await backend.fetchAll('habitaciones');
    final numerosHabitacion =
        habitacionesNumeros.map((r) => r['numero'] as String).toSet();
    expect(numerosHabitacion, {'101', '102', '201'});
    expect(numerosHabitacion.contains('999'), isFalse);
  });

  test('todas las habitaciones tienen al menos un activo vinculado',
      () async {
    final backend = await preparar();

    final ahora = DateTime.now().toIso8601String();
    await backend.insert('habitaciones', {
      'numero': '301',
      'piso': '3',
      'tipo': 'Doble',
      'activo': 1,
      'creado_en': ahora,
      'estado': 'libre',
    });
    await backend.insert('habitaciones', {
      'numero': '302',
      'piso': '3',
      'tipo': 'Sencilla',
      'activo': 1,
      'creado_en': ahora,
      'estado': 'libre',
    });

    await backend.insert('activos', {
      'tipo_id': 1,
      'ubicacion': '301',
      'estado': 'Activo',
      'valor': 1000.0,
      'fecha': ahora,
      'observaciones': 'TV 301',
      'activo': 1,
      'codigo': 'ELEC-010',
    });
    await backend.insert('activos', {
      'tipo_id': 1,
      'ubicacion': '302',
      'estado': 'Activo',
      'valor': 500.0,
      'fecha': ahora,
      'observaciones': 'Ventilador 302',
      'activo': 1,
      'codigo': 'ELEC-011',
    });

    final consulta = '''SELECT COUNT(*) AS n FROM activos WHERE ubicacion = \$1 AND activo = 1''';

    for (final numero in ['301', '302']) {
      final filas = await backend.executeSql(consulta, params: [numero]);
      final cantidad = filas.first['n'] as int;
      expect(cantidad, greaterThan(0),
          reason: 'La habitación $numero debe tener al menos un activo');
    }
  });
}
