/// Migraciones del esquema SQLite del módulo POS.
///
/// Se ejecutan después de crear la base de datos inicial para agregar
/// columnas o tablas que faltan en bases creadas con versiones anteriores.
/// Actualmente la versión 1 ya incluye todo el esquema, así que esta
/// función es un placeholder para futuras migraciones.
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> migrarEsquemaSqlitePos(Database db) async {
  // No hay migraciones pendientes en la versión 1.
  // Aquí se agregarían ALTER TABLE para bases creadas con esquemas previos.
}
