import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/postgres_providers.dart';
import '../../../core/data/postgres_service.dart';
import '../../../core/network/postgres_client.dart';
import 'hostel_catalogo_cache.dart';
import 'hostel_conexion.dart';
import 'hostel_db_backend.dart';
import 'hostel_postgres_backend.dart';
import 'hostel_sqlite_init.dart';

/// Notifier que inicializa el backend de base de datos de Hostelería una sola
/// vez y expone el resultado de forma síncrona mediante [state].
///
/// Esto permite acceder al repositorio sin esperar un `FutureProvider`, lo que
/// evita que el repo sea `null` mientras se carga o tras un error transitorio.
///
/// Selección de backend por modo de compilación:
/// - **Release (producción):** PostgreSQL compartido con el POS. Si la
///   conexión falla (proxy SQL caído, 502, timeout), [state] queda `null` y
///   la UI muestra un error de conexión. Nunca cae silenciosamente a SQLite.
/// - **Debug (pruebas):** SQLite local. Nunca se intenta conectar a Postgres,
///   así que la app siempre funciona con la base local incluso sin red.
class HostelDbStateNotifier extends StateNotifier<HostelDbBackend?> {
  HostelDbStateNotifier(this._ref) : super(null) {
    _inicializar();
  }

  final Ref _ref;

  Future<void> reintentar() async {
    state = null;
    await _inicializar();
  }

  Future<void> _inicializar() async {
    _ref.read(hostelConexionProvider.notifier).conectando();
    // ---------------------------------------------------------------
    // PRODUCCIÓN: PostgreSQL obligatorio. Sin fallback silencioso.
    // ---------------------------------------------------------------
    if (kReleaseMode) {
      PostgresService pg;
      try {
        final pool = await _ref.read(postgresPoolProvider.future);
        pg = PostgresService(pool);
      } catch (e) {
        // No hay conexión a Postgres: [state] queda null y la UI mostrará
        // el mensaje de error de conexión.
        state = null;
        _ref.read(hostelConexionProvider.notifier).fallo(e);
        return;
      }
      state = PostgresDbBackend(
        pg,
        catalogoCache: HostelCatalogoCache(
          _ref.read(cacheServiceProvider).valueOrNull,
        ),
      );
      _ref.read(hostelConexionProvider.notifier).conectado();
      return;
    }

    // ---------------------------------------------------------------
    // DEBUG: SQLite local obligatorio. Nunca se toca Postgres para
    // escribir, pero sí se lee para importar datos maestros
    // (tipos_habitacion, habitaciones, etc.) si hay conexión disponible.
    // ---------------------------------------------------------------
    try {
      PostgresService? pg;
      try {
        final pool = await _ref.read(postgresPoolProvider.future).timeout(
              const Duration(seconds: 3),
            );
        pg = PostgresService(pool);
      } catch (_) {
        pg = null;
      }
      final backend = await initHosteleriaSqlite(origenPostgres: pg);
      state = backend;
      _ref.read(hostelConexionProvider.notifier).conectado();
      return;
    } catch (e) {
      // Si SQLite no se puede crear, queda null y la UI mostrará el error.
      state = null;
      _ref.read(hostelConexionProvider.notifier).fallo(e);
    }
  }
}

/// Proveedor del backend de base de datos. El valor es síncrono
/// (`HostelDbBackend?`) una vez que el notifier terminó de inicializarse.
final hostelDbBackendProvider =
    StateNotifierProvider<HostelDbStateNotifier, HostelDbBackend?>((ref) {
  return HostelDbStateNotifier(ref);
});
