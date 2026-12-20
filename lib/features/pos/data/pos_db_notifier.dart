/// Notifier que inicializa el backend de base de datos del POS una sola vez
/// y expone el resultado de forma síncrona mediante [state].
///
/// Esto permite acceder al repositorio sin esperar un `FutureProvider`, lo que
/// evita que el repo sea `null` mientras se carga o tras un error transitorio.
///
/// Selección de backend:
/// - **Release (producción):** PostgreSQL compartido con Hostelería.
/// - **Debug (pruebas):** SQLite local (`.db` junto al ejecutable) para no
///   tocar la base real. Si SQLite no se puede abrir, cae a Postgres.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/data/postgres_service.dart';
import '../../../core/network/postgres_client.dart';
import '../../../features/hosteleria/data/hostel_db_backend.dart';
import '../../../features/hosteleria/data/hostel_postgres_backend.dart';
import 'pos_sqlite_backend.dart';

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

    // Pruebas (debug) o producción sin Postgres configurado: SQLite local.
    try {
      final backend = PosSqliteDbBackend(_getLocalDbPath());
      await backend.open();
      state = backend;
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

  /// Ruta del archivo SQLite local del POS.
  String _getLocalDbPath() {
    final dir = Directory.current.path;
    return p.join(dir, 'lycoris_pos.db');
  }

  /// Retorna true si el backend actual es PostgreSQL (producción).
  bool get esPostgres => state is PostgresDbBackend;

  /// Retorna true si el backend actual es SQLite (modo pruebas).
  bool get esSqliteLocal => state is PosSqliteDbBackend;
}

/// Proveedor del backend de base de datos del POS.
///
/// Expone el backend de forma síncrona gracias a [PosDbStateNotifier].
/// Si el backend aún no se ha inicializado o falló, devuelve null.
final posDbBackendProvider =
    StateNotifierProvider<PosDbStateNotifier, HostelDbBackend?>((ref) {
  return PosDbStateNotifier(ref);
});
