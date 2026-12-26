import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/http_sql_retry.dart';
import '../../../core/network/postgres_client.dart';
import 'hostel_conexion_estado.dart';
import 'hostel_db_notifier.dart';

class HostelConexionController extends StateNotifier<HostelConexionEstado> {
  HostelConexionController(this._reintentarBackend)
      : super(const HostelConexionEstado(estado: HostelEstadoConexion.conectando)) {
    observarProxySql(
      onReintento: (espera, intento, error) {
        if (mounted) {
          state = state.copyWith(
            pendienteReintento: true,
            latencia: null,
            mensaje: 'Servidor lento, reintentando (${intento + 1})…',
          );
        }
      },
      onLatencia: (latencia) {
        if (mounted) {
          state = state.copyWith(latencia: latencia, pendienteReintento: false);
        }
      },
    );
  }

  final Future<void> Function() _reintentarBackend;
  bool _enCurso = false;

  void conectando() {
    if (mounted) {
      state = const HostelConexionEstado(estado: HostelEstadoConexion.conectando);
    }
  }

  void conectado({Duration? latencia}) {
    if (mounted) {
      state = HostelConexionEstado(
        estado: HostelEstadoConexion.conectado,
        latencia: latencia,
      );
    }
  }

  void fallo(Object error) {
    if (!mounted) return;
    final estado = clasificarFalloConexionHosteleria(error);
    state = HostelConexionEstado(
      estado: estado,
      mensaje: mensajeFalloConexionHosteleria(error),
    );
  }

  Future<void> reintentar() async {
    if (_enCurso) return;
    _enCurso = true;
    try {
      const backoffs = [
        Duration.zero,
        Duration(milliseconds: 600),
        Duration(seconds: 2),
      ];
      for (var i = 0; i < backoffs.length; i++) {
        conectando();
        if (backoffs[i] > Duration.zero) {
          await Future<void>.delayed(backoffs[i]);
        }
        try {
          await _reintentarBackend();
          return;
        } catch (e) {
          fallo(e);
          final clasificacion = clasificarFalloConexionHosteleria(e);
          if (clasificacion == HostelEstadoConexion.sinConfigurar ||
              (i == backoffs.length - 1) ||
              !esFalloTransitorioProxy(e)) {
            return;
          }
        }
      }
    } finally {
      _enCurso = false;
    }
  }
}

final hostelConexionProvider =
    StateNotifierProvider<HostelConexionController, HostelConexionEstado>((ref) {
  return HostelConexionController(() async {
    await ref.read(hostelDbBackendProvider.notifier).reintentar();
    if (ref.read(hostelDbBackendProvider) == null) {
      throw StateError('No se pudo abrir la base de datos de Hostelería');
    }
  });
});
