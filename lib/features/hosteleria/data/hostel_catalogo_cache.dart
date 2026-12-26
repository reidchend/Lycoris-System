import 'package:control_entradas_salidas/core/data/cache_service.dart';

/// Catálogos poco volátiles que se sirven desde caché local con
/// stale-while-revalidate mientras el servidor responde.
const hostelTablasCacheables = <String>{
  'tipos_habitacion',
  'habitaciones',
  'usuarios',
};

class HostelCatalogoCache {
  HostelCatalogoCache(this._cache);

  final CacheService? _cache;
  static const ttl = Duration(minutes: 10);

  Future<List<Map<String, dynamic>>> fetchAll(
    String table, {
    String? orderBy,
    bool ascending = true,
    required Future<List<Map<String, dynamic>>> Function() cargar,
  }) async {
    final cache = _cache;
    if (cache == null) return cargar();

    final key = 'cache_hostel_cat_${table}_${orderBy ?? ''}_$ascending';
    final fresco = cache.get<List<dynamic>>(key, ttl: ttl);
    if (fresco != null) return _convertir(fresco.data);

    final stale = cache.getStale<List<dynamic>>(key);
    if (stale != null) {
      _refrescar(key, cargar, cache);
      return _convertir(stale.data);
    }

    final datos = await cargar();
    await _guardar(cache, key, datos);
    return datos;
  }

  void _refrescar(
    String key,
    Future<List<Map<String, dynamic>>> Function() cargar,
    CacheService cache,
  ) {
    cargar().then((datos) => _guardar(cache, key, datos)).catchError((_) {});
  }

  Future<void> _guardar(
    CacheService cache,
    String key,
    List<Map<String, dynamic>> datos,
  ) async {
    try {
      await cache.put(key, datos);
    } catch (_) {}
  }

  static List<Map<String, dynamic>> _convertir(List<dynamic> datos) =>
      datos.map((e) => Map<String, dynamic>.from(e as Map)).toList();
}
