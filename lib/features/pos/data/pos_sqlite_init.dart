/// Inicializaci��n de SQLite para el m��dulo POS.
///
/// Al abrir la app de POS se detecta si existe un archivo `.db`
/// junto al ejecutable.
/// - Si no existe: se crea con todo el esquema del POS e importa los
///   datos maestros (mesas, habitaciones, tipos_habitacion, platos,
///   productos, categorias, etc.) desde PostgreSQL si estǭ disponible,
///   para que el grid muestre los datos reales sin tocar la BD original.
/// - Si existe: se abre tal cual.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:control_entradas_salidas/core/data/postgres_service.dart';

import 'pos_sqlite_backend.dart';

/// Nombre del archivo de base de datos local del POS.
const _dbFileName = 'lycoris_pos.db';

/// Retorna la ruta completa del archivo `.db` del POS.
///
/// Se ubica en el mismo directorio del ejecutable para que sea fǭcil de
/// encontrar y respaldar.
Future<String> getPosDbPath() async {
  final exe = Platform.script.toFilePath();
  final dir = p.dirname(exe);
  return p.join(dir, _dbFileName);
}

/// Abre (o crea) la base de datos SQLite del POS y ejecuta el esquema
/// completo. Retorna un [PosSqliteDbBackend] listo para usar.
///
/// Si hay una conexi��n PostgreSQL disponible, importa los datos maestros
/// desde Postgres a SQLite para que el usuario vea sus datos reales sin
/// tocar la BD original.
Future<PosSqliteDbBackend> initPosSqlite({
  PostgresService? origenPostgres,
}) async {
  PosSqliteDbBackend.initFFI();
  final backend = PosSqliteDbBackend(await getPosDbPath());
  await backend.open();

  // Importar datos maestros desde Postgres si estǭ disponible.
  if (origenPostgres != null) {
    await _importarDatosMaestrosDesdePostgres(origenPostgres, backend);
  }

  return backend;
}

/// Copia los datos maestros desde PostgreSQL a SQLite.
///
/// Solo lee de Postgres; nunca escribe en la BD original.
Future<void> _importarDatosMaestrosDesdePostgres(
  PostgresService pg,
  PosSqliteDbBackend sqlite,
) async {
  final tablas = [
    'usuarios',
    'pos_mesas',
    'habitaciones',
    'tipos_habitacion',
    'platos_categorias',
    'platos',
    'categorias',
    'productos',
    'plato_ingredientes',
    'plato_contornos',
    'existencias',
  ];

  for (final tabla in tablas) {
    try {
      final filas = await pg.executeSql('SELECT * FROM $tabla');
      if (filas.isEmpty) continue;

      final columnasDestino = await _columnasDe(sqlite, tabla);

      for (final fila in filas) {
        final filaFiltrada = <String, dynamic>{};
        for (final col in columnasDestino) {
          if (fila.containsKey(col)) {
            filaFiltrada[col] = fila[col];
          }
        }
        if (filaFiltrada.isNotEmpty) {
          await sqlite.insert(tabla, filaFiltrada);
        }
      }
    } catch (_) {
      // Si falla la importaci��n de una tabla, continuamos con la siguiente.
    }
  }
}

/// Retorna los nombres de columna de una tabla en SQLite.
Future<List<String>> _columnasDe(
  PosSqliteDbBackend sqlite,
  String tabla,
) async {
  final filas = await sqlite.executeSql('PRAGMA table_info($tabla)');
  return filas.map((f) => f['name'] as String).toList();
}
