import 'dart:async';

import 'package:http/http.dart' as http;

enum SqlFallo { red, servidor, sql }

SqlFallo clasificarFalloProxy(Object error) {
  if (error is TimeoutException) return SqlFallo.red;
  if (error is http.ClientException) {
    final tipo = error.runtimeType.toString();
    if (tipo.contains('Handshake') ||
        tipo.contains('Tls') ||
        tipo.contains('Certificate')) {
      return SqlFallo.sql;
    }
    return SqlFallo.red;
  }
  if (error is StateError) {
    final msg = error.message;
    final match = RegExp(
            r'Proxy SQL:? (?:error\s+(\d{3})|respuesta inválida \((\d{3})\))')
        .firstMatch(msg);
    if (match != null) {
      final status = int.tryParse(match.group(1) ?? match.group(2) ?? '') ?? 0;
      if (status >= 502 || status == 0) return SqlFallo.servidor;
    }
  }
  return SqlFallo.sql;
}

bool esFalloTransitorioProxy(Object error) {
  final fallo = clasificarFalloProxy(error);
  return fallo == SqlFallo.red || fallo == SqlFallo.servidor;
}

Duration backoffProxy(int intento) =>
    Duration(milliseconds: 400 * (1 << (intento - 1)));
