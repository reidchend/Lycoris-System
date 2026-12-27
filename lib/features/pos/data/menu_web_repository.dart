import 'dart:convert';

import '../../hosteleria/data/hostel_db_backend.dart';
import 'menu_web_models.dart';

class MenuWebRepository {
  MenuWebRepository(this._db);
  final HostelDbBackend _db;

  Future<List<MenuPedidoWeb>> getPedidos({String? estado, int limit = 100}) async {
    final params = <dynamic>[];
    var where = '';
    if (estado != null && estado.isNotEmpty) {
      params.add(estado);
      where = 'WHERE p.estado = \$1';
    }
    params.add(limit);
    final limitIdx = params.length;
    final rows = await _db.executeSql(
      '''
      SELECT p.*, m.numero AS mesa_numero, h.numero AS habitacion_numero
        FROM menu_pedidos_web p
        LEFT JOIN pos_mesas m ON m.id = p.mesa_id
        LEFT JOIN habitaciones h ON h.id = p.habitacion_id
        $where
       ORDER BY p.created_at DESC
       LIMIT \$$limitIdx
      ''',
      params: params,
    );
    return rows.map(MenuPedidoWeb.fromMap).toList();
  }

  Future<int> contarNuevos() async {
    final rows = await _db.executeSql(
      "SELECT COUNT(*) AS c FROM menu_pedidos_web WHERE estado = 'nuevo'",
    );
    if (rows.isEmpty) return 0;
    final v = rows.first['c'];
    return (v as num?)?.toInt() ?? 0;
  }

  Future<void> marcarEstado(int id,
      {String? estado, String? pagoEstado, int? comandaId,
      String? estadoEsperado}) async {
    final sets = <String>['updated_at = \$1'];
    final params = <dynamic>[DateTime.now().toIso8601String()];
    if (estado != null) { params.add(estado); sets.add('estado = \$${params.length}'); }
    if (pagoEstado != null) { params.add(pagoEstado); sets.add('pago_estado = \$${params.length}'); }
    if (comandaId != null) { params.add(comandaId); sets.add('comanda_id = \$${params.length}'); }
    params.add(id);
    var where = 'WHERE id = \$${params.length}';
    if (estadoEsperado != null) {
      params.add(estadoEsperado);
      where += ' AND estado = \$${params.length}';
    }
    await _db.executeCommand(
      'UPDATE menu_pedidos_web SET ${sets.join(', ')} $where',
      params: params,
    );
  }

  Future<void> confirmarPago(int id) => marcarEstado(id, pagoEstado: 'confirmado', estadoEsperado: 'aceptado');
  Future<void> rechazar(int id) => marcarEstado(id, estado: 'rechazado', estadoEsperado: 'nuevo');
  Future<void> aceptar(int id, {int? comandaId}) => marcarEstado(id, estado: 'aceptado', comandaId: comandaId, estadoEsperado: 'nuevo');

  static String encodeItems(List<Map<String, dynamic>> items) => jsonEncode(items);
}
