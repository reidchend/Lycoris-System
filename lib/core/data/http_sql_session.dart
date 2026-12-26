import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'http_sql_retry.dart';
import 'sql_session.dart';

/// Sesión SQL para Flutter web y para el proxy HTTPS del servidor.
///
/// Ejecuta las queries contra el proxy `/proxy-sql` (`tool/server.py`), que
/// habla con PostgreSQL server-side. El driver nativo usa `dart:io` (sockets),
/// que no existe en web, por eso las sentencias viajan por HTTP.
///
/// Transacciones: una sesión raíz (sin [txId]) hace `begin`, obtiene un txid y
/// crea una sesión hija; las sentencias se envían con ese txid y termina con
/// `commit`/`rollback` en el servidor.
class HttpSqlSession implements SqlSession {
  HttpSqlSession({
    String? baseUrl,
    this.token,
    this.txId,
    http.Client? client,
    this.connectTimeout = const Duration(seconds: 6),
    this.readTimeout = const Duration(seconds: 15),
    this.maxReintentos = 2,
    this.onReintento,
    this.onLatencia,
  })  : _baseUrl = baseUrl ?? Uri.base.resolve('/proxy-sql').toString(),
        _client = client ?? http.Client();

  final String _baseUrl;

  /// URL efectiva del proxy. Visible para tests: en web depende de
  /// `Uri.base`, así que no se puede afirmar sin levantar la sesión.
  String get baseUrlForTest => _baseUrl;

  /// Token compartido que valida `tool/server.py`. Sin él el proxy responde
  /// 401, porque ejecuta SQL arbitrario con las credenciales del servidor.
  final String? token;

  /// Identificador de la transacción abierta (null = sesión raíz).
  final String? txId;
  final http.Client _client;

  final Duration connectTimeout;
  final Duration readTimeout;
  final int maxReintentos;
  final void Function(Duration espera, int intento, Object error)? onReintento;
  final void Function(Duration latencia)? onLatencia;

  @override
  Future<SqlResult> execute(
    String sql, {
    List<Object?>? parameters,
  }) async {
    final payload = await _request(
      'execute',
      sql: sql,
      txid: txId,
      params: parameters,
    );
    final rows = (payload['rows'] as List<dynamic>? ?? const [])
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
    return SqlResult(
      rows: rows,
      affectedRows: (payload['affectedRows'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<T> runTx<T>(Future<T> Function(SqlSession tx) action) async {
    if (txId != null) {
      throw StateError('Transacciones anidadas no soportadas por el proxy');
    }
    final begin = await _request('begin');
    final beginTxId = begin['txid'] as String?;
    if (beginTxId == null) {
      throw StateError('El proxy no devolvió txid');
    }
    final tx = HttpSqlSession(
      baseUrl: _baseUrl,
      token: token,
      txId: beginTxId,
      client: _client,
      connectTimeout: connectTimeout,
      readTimeout: readTimeout,
      maxReintentos: maxReintentos,
      onReintento: onReintento,
      onLatencia: onLatencia,
    );
    try {
      final result = await action(tx);
      await _request('commit', txid: beginTxId);
      return result;
    } catch (_) {
      try {
        await _request('rollback', txid: beginTxId);
      } catch (_) {
        // El rollback pudo fallar porque el proxy ya no existe (p. ej. expiró).
      }
      rethrow;
    }
  }

  /// Llama al proxy y parsea la respuesta JSON uniforme.
  ///
  /// Reintenta solo lecturas/escrituras autónomas y `begin` ante fallos de red
  /// o 502/503/504. Nunca reintenta dentro de una transacción abierta (evita
  /// duplicar escrituras) ni errores SQL del servidor.
  Future<Map<String, dynamic>> _request(
    String action, {
    String? sql,
    String? txid,
    List<Object?>? params,
  }) async {
    final body = <String, dynamic>{
      'action': action,
      if (sql != null) 'sql': sql,
      if (txid != null) 'txid': txid,
      if (params != null) 'params': params.map(_encodeValue).toList(),
    };
    final reintentable =
        txId == null && (action == 'execute' || action == 'begin');
    final intentos = reintentable ? maxReintentos + 1 : 1;

    for (var intento = 1; intento <= intentos; intento++) {
      final inicio = DateTime.now();
      try {
        final res = await _client
            .post(
              Uri.parse(_baseUrl),
              headers: {
                'Content-Type': 'application/json',
                if (token != null && token!.isNotEmpty)
                  'X-Proxy-Token': token!,
              },
              body: jsonEncode(body),
            )
            .timeout(connectTimeout + readTimeout);
        onLatencia?.call(DateTime.now().difference(inicio));

        final Map<String, dynamic> decoded;
        try {
          decoded = jsonDecode(res.body) as Map<String, dynamic>;
        } catch (_) {
          throw StateError('Proxy SQL: respuesta inválida (${res.statusCode})');
        }
        if (res.statusCode >= 400) {
          throw StateError('Proxy SQL error ${res.statusCode}: '
              '${decoded['error'] ?? res.body}');
        }
        return decoded;
      } catch (e) {
        if (intento < intentos && esFalloTransitorioProxy(e)) {
          final espera = backoffProxy(intento);
          onReintento?.call(espera, intento, e);
          await Future<void>.delayed(espera);
          continue;
        }
        rethrow;
      }
    }
    throw StateError('Proxy SQL: sin intentos disponibles');
  }

  /// Valores que el driver nativo aceptaría (DateTime, etc.) → JSON.
  static Object? _encodeValue(Object? v) {
    if (v is DateTime) return v.toUtc().toIso8601String();
    return v;
  }
}
