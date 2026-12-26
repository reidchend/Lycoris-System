import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:control_entradas_salidas/core/config/db_config.dart';
import 'package:control_entradas_salidas/core/data/cache_service.dart';
import 'package:control_entradas_salidas/core/data/http_sql_retry.dart';
import 'package:control_entradas_salidas/core/data/http_sql_session.dart';
import 'package:control_entradas_salidas/core/network/descubrimiento_servidor.dart';
import 'package:control_entradas_salidas/core/network/postgres_client.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_catalogo_cache.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_conexion_estado.dart';

class _ColaClient extends http.BaseClient {
  _ColaClient(this._respuestas);

  final List<http.Response> _respuestas;
  int llamadas = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final index = llamadas++;
    final res = index < _respuestas.length
        ? _respuestas[index]
        : _respuestas.last;
    return http.StreamedResponse(
      Stream.value(utf8.encode(res.body)),
      res.statusCode,
      headers: res.headers,
      request: request,
    );
  }
}

http.Response _json(Object body, [int status = 200]) =>
    http.Response(body is String ? body : '{"rows":[],"affectedRows":0}', status);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HttpSqlSession reintentos', () {
    test('reintenta ante 502 y tiene exito', () async {
      final client = _ColaClient([
        _json('<html>502 Bad Gateway</html>', 502),
        _json('{"rows":[{"id":1}],"affectedRows":1}'),
      ]);
      final reintentos = <int>[];
      final session = HttpSqlSession(
        baseUrl: 'https://proxy.test/proxy-sql',
        client: client,
        onReintento: (_, intento, __) => reintentos.add(intento),
      );

      final res = await session.execute('SELECT id');
      expect(res.rows.first['id'], 1);
      expect(client.llamadas, 2);
      expect(reintentos, [1]);
    });

    test('no reintenta errores SQL', () async {
      final client = _ColaClient([
        _json('{"error":"no existe la columna estado"}', 500),
      ]);
      final session = HttpSqlSession(
        baseUrl: 'https://proxy.test/proxy-sql',
        client: client,
      );
      expect(
        () => session.execute('SELECT estado FROM hosteleria_sesiones'),
        throwsA(isA<StateError>()),
      );
      expect(client.llamadas, 1);
    });

    test('no reintenta sentencias dentro de una transaccion', () async {
      final client = _ColaClient([
        _json('{"txid":"tx-1"}'),
        _json('<html>502</html>', 502),
        _json('{"txid":""}'),
      ]);
      final session = HttpSqlSession(
        baseUrl: 'https://proxy.test/proxy-sql',
        client: client,
      );
      await expectLater(
        () => session.runTx((tx) => tx.execute('INSERT INTO x VALUES (1)')),
        throwsA(isA<StateError>()),
      );
      expect(client.llamadas, 3);
    });

    test('clasificacion y backoff', () {
      expect(
        clasificarFalloProxy(
          TimeoutException('tarde'),
        ),
        SqlFallo.red,
      );
      expect(
        clasificarFalloProxy(
          StateError('Proxy SQL error 503: unavailable'),
        ),
        SqlFallo.servidor,
      );
      expect(
        clasificarFalloProxy(
          StateError('Proxy SQL error 409: duplicado'),
        ),
        SqlFallo.sql,
      );
      expect(backoffProxy(1), const Duration(milliseconds: 400));
      expect(backoffProxy(2), const Duration(milliseconds: 800));
    });
  });

  group('initializePostgres', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await DbConfig.save(
        const DbConfig(
          host: '',
          port: 5432,
          database: '',
          user: '',
          password: '',
          proxyUrl: 'https://cache-valida.trycloudflare.com',
          proxyToken: 'tok',
        ),
      );
    });

    test('usa la URL cacheada si responde sin consultar el Gist', () async {
      final client = _ColaClient([
        _json('{"rows":[{"ok":1}],"affectedRows":1}'),
      ]);
      final descubridor = DescubridorServidor(
        endpoint: Uri.parse('http://127.0.0.1:1/gist'),
      );
      final session = await initializePostgres(
        forzarProxy: true,
        descubridor: descubridor,
        client: client,
      );
      expect((session as HttpSqlSession).baseUrlForTest,
          'https://cache-valida.trycloudflare.com/proxy-sql');
      expect(descubridor.ultimoFallo, isNull);
      expect(client.llamadas, 1);
    });
  });

  group('HostelCatalogoCache', () {
    late CacheService cache;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      cache = CacheService(await SharedPreferences.getInstance());
    });

    Future<List<Map<String, dynamic>>> cargar(int id) async => [
          {'id': id},
        ];

    test('sirve fresco sin llamar al servidor', () async {
      final catalogo = HostelCatalogoCache(cache);
      await catalogo.fetchAll(
        'habitaciones',
        cargar: () => cargar(1),
      );
      var llamadas = 0;
      final datos = await catalogo.fetchAll(
        'habitaciones',
        cargar: () {
          llamadas++;
          return cargar(2);
        },
      );
      expect(datos.first['id'], 1);
      expect(llamadas, 0);
    });

    test('sirve stale y refresca en segundo plano', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'cache_hostel_cat_habitaciones__true',
        '{"data":[{"id":99}],"cachedAt":"2020-01-01T00:00:00.000Z"}',
      );
      final catalogo = HostelCatalogoCache(cache);
      final datos = await catalogo.fetchAll(
        'habitaciones',
        cargar: () => cargar(7),
      );
      expect(datos.first['id'], 99);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final refrescado = await catalogo.fetchAll(
        'habitaciones',
        cargar: () => cargar(7),
      );
      expect(refrescado.first['id'], 7);
    });
  });

  group('clasificacion de fallos de conexion', () {
    test('distingue sin red, lento, caido y sin configurar', () {
      expect(
        clasificarFalloConexionHosteleria(
          StateError('Sin red: Failed host lookup'),
        ),
        HostelEstadoConexion.sinRed,
      );
      expect(
        clasificarFalloConexionHosteleria(TimeoutException('tarde')),
        HostelEstadoConexion.servidorLento,
      );
      expect(
        clasificarFalloConexionHosteleria(
          StateError('Proxy SQL error 502: Bad Gateway'),
        ),
        HostelEstadoConexion.servidorCaido,
      );
      expect(
        mensajeFalloConexionHosteleria(TimeoutException('tarde')),
        contains('tarda en responder'),
      );
    });
  });
}
