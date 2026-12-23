/// Notifier que inicializa el backend de base de datos del POS una sola vez
/// y expone el resultado de forma síncrona mediante [state].
///
/// Esto permite acceder al repositorio sin esperar un `FutureProvider`, lo que
/// evita que el repo sea `null` mientras se carga o tras un error transitorio.
///
/// Selección de backend:
/// - **Release (producción):** PostgreSQL compartido con Hostelería.
/// - **Debug (pruebas):** SQLite local compartido con Hostelería
///   (`lycoris_hosteleria.db`) para no tocar la base real.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/postgres_providers.dart';
import '../../../core/data/postgres_service.dart';
import '../../../core/network/postgres_client.dart';
import '../../../features/hosteleria/data/hostel_db_backend.dart';
import '../../../features/hosteleria/data/hostel_postgres_backend.dart';
import '../../../features/hosteleria/data/hostel_sqlite_backend.dart';
import '../../../features/hosteleria/data/hostel_sqlite_init.dart';

/// Notifier que inicializa el backend de base de datos del POS una sola vez.
class PosDbStateNotifier extends StateNotifier<HostelDbBackend?> {
  PosDbStateNotifier(this._ref) : super(null) {
    _inicializar();
  }

  final Ref _ref;

  Future<void> _inicializar() async {
    PostgresService? pg;

    // En release mode, esperar a que el pool de PostgreSQL esté listo.
    if (kReleaseMode) {
      try {
        final pool = await _ref.read(postgresPoolProvider.future);
        pg = PostgresService(pool);
      } catch (_) {
        pg = null;
      }
    }

    // Producción: usar PostgreSQL compartido con Hostelería.
    if (kReleaseMode && pg != null) {
      state = PostgresDbBackend(pg);
      return;
    }

    // Pruebas (debug): usar el mismo SQLite que Hostelería
    // (lycoris_hosteleria.db) para compartir datos entre ambos módulos.
    // `initHosteleriaSqlite` llama a `SqliteDbBackend.initFFI()` y ejecuta
    // el esquema completo (incluida la copia de tablas de PostgreSQL).
    // Intenta importar datos maestros desde PG si hay conexión disponible.
    try {
      PostgresService? pg;
      if (!kReleaseMode) {
        try {
          final pool = await _ref.read(postgresPoolProvider.future).timeout(
            const Duration(seconds: 3),
          );
          pg = PostgresService(pool);
        } catch (_) {
          pg = null;
        }
      }
      state = await initHosteleriaSqlite(origenPostgres: pg);
      return;
    } catch (_) {}

    // Último recurso: Postgres directo si SQLite no se pudo crear.
    try {
      if (pg != null) {
        state = PostgresDbBackend(pg);
        return;
      }
    } catch (_) {}

    state = null;
  }

  /// Retorna true si el backend actual es PostgreSQL (producción).
  bool get esPostgres => state is PostgresDbBackend;

  /// Retorna true si el backend actual es SQLite (modo pruebas).
  bool get esSqliteLocal => state is SqliteDbBackend;
}

/// Proveedor del backend de base de datos del POS.
///
/// Expone el backend de forma síncrona gracias a [PosDbStateNotifier].
/// Si el backend aún no se ha inicializado o falló, devuelve null.
final posDbBackendProvider =
    StateNotifierProvider<PosDbStateNotifier, HostelDbBackend?>((ref) {
  return PosDbStateNotifier(ref);
});
