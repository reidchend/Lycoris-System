// ignore_for_file: deprecated_member_use
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:control_entradas_salidas/core/data/postgres_service.dart';
import 'package:control_entradas_salidas/core/data/sql_session.dart';
import 'package:control_entradas_salidas/core/models/pos_cierre_models.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_repository.dart';
import 'package:control_entradas_salidas/features/pos/data/pos_ventas_repository.dart';
import 'package:control_entradas_salidas/features/pos/data/reporte_cierre_texto.dart';
import 'package:control_entradas_salidas/features/reportes/presentation/widgets/reporte_simple_view.dart';

/// Adaptador `SqlSession` sobre SQLite real en memoria para probar los
/// repositorios del POS (que emiten SQL Postgres via `PgQueryBuilder` y
/// `PostgresService`) sin necesidad de un servidor PostgreSQL.
class _SqliteSession implements SqlSession {
  _SqliteSession(this.exec);

  final DatabaseExecutor exec;

  @override
  Future<SqlResult> execute(String sql, {List<Object?>? parameters}) async {
    final params = parameters ?? const <Object?>[];
    final trimmed = sql.trim();
    if (trimmed.contains('information_schema')) {
      return const SqlResult(rows: [], affectedRows: 0);
    }

    final bound = <Object?>[];
    var s = trimmed.replaceAllMapped(RegExp(r'\$(\d+)'), (m) {
      final idx = int.parse(m.group(1)!) - 1;
      bound.add(params[idx]);
      return '?';
    });

    s = s
        .replaceAll(RegExp(r'\s+FOR UPDATE$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\bILIKE\b'), 'LIKE')
        .replaceAll('IS NOT DISTINCT FROM', 'IS')
        .replaceAll('IS DISTINCT FROM', 'IS NOT');

    final upper = s.toUpperCase();
    if (upper.startsWith('INSERT')) {
      final retIdx = upper.lastIndexOf(' RETURNING ');
      if (retIdx >= 0) {
        final returning = s.substring(retIdx + 11).trim();
        final insertSql = s.substring(0, retIdx);
        final id = await exec.rawInsert(insertSql, bound);
        if (returning == 'id') {
          return SqlResult(
            rows: [
              {'id': id}
            ],
            affectedRows: 1,
          );
        }
        final tableMatch =
            RegExp(r'^INSERT\s+INTO\s+(\w+)', caseSensitive: false)
                .firstMatch(insertSql);
        final table = tableMatch?.group(1) ?? '';
        final rows = await exec.rawQuery(
          'SELECT * FROM $table WHERE id = ?',
          [id],
        );
        return SqlResult(rows: _mapRows(rows), affectedRows: rows.length);
      }
      await exec.rawInsert(s, bound);
      return const SqlResult(rows: [], affectedRows: 1);
    }

    if (upper.startsWith('UPDATE')) {
      final n = await exec.rawUpdate(s, bound);
      return SqlResult(rows: const [], affectedRows: n);
    }
    if (upper.startsWith('DELETE')) {
      final n = await exec.rawDelete(s, bound);
      return SqlResult(rows: const [], affectedRows: n);
    }

    final rows = await exec.rawQuery(s, bound);
    return SqlResult(rows: _mapRows(rows), affectedRows: rows.length);
  }

  static List<Map<String, dynamic>> _mapRows(List<Map<String, Object?>> rows) =>
      [for (final r in rows) Map<String, dynamic>.from(r)];

  @override
  Future<T> runTx<T>(Future<T> Function(SqlSession tx) action) async {
    final e = exec;
    if (e is Database) {
      return e.transaction((txn) => action(_SqliteSession(txn)));
    }
    return action(this);
  }
}

const _ddl = <String>[
  '''CREATE TABLE usuarios (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    nombre TEXT NOT NULL,
    pin_hash TEXT,
    activo INTEGER DEFAULT 1,
    creado_en TEXT NOT NULL,
    updated_at TEXT,
    nivel TEXT NOT NULL DEFAULT 'basico'
  )''',
  '''CREATE TABLE categorias (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    nombre TEXT NOT NULL,
    descripcion TEXT,
    activo INTEGER DEFAULT 1,
    created_at TEXT,
    updated_at TEXT
  )''',
  '''CREATE TABLE platos_categorias (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    nombre TEXT NOT NULL,
    activo INTEGER DEFAULT 1,
    created_at TEXT,
    updated_at TEXT
  )''',
  '''CREATE TABLE productos (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    nombre TEXT NOT NULL,
    codigo TEXT,
    descripcion TEXT,
    categoria_id INTEGER,
    es_pesable INTEGER DEFAULT 0,
    requiere_foto_peso INTEGER DEFAULT 0,
    peso_unitario REAL,
    precio_venta REAL DEFAULT 0,
    unidad_medida TEXT DEFAULT 'unidad',
    stock_actual REAL DEFAULT 0,
    stock_minimo REAL DEFAULT 0,
    activo INTEGER DEFAULT 1,
    tipo TEXT NOT NULL DEFAULT 'ninguno',
    almacen_predeterminado TEXT DEFAULT 'principal',
    created_at TEXT,
    updated_at TEXT
  )''',
  '''CREATE TABLE platos (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    nombre TEXT NOT NULL,
    categoria_id INTEGER NOT NULL,
    precio_venta REAL DEFAULT 0,
    activo INTEGER DEFAULT 1,
    es_contorno INTEGER DEFAULT 0,
    lleva_contornos INTEGER DEFAULT 0,
    created_at TEXT,
    updated_at TEXT,
    tipo TEXT NOT NULL DEFAULT 'plato',
    imagen_url TEXT
  )''',
  '''CREATE TABLE plato_ingredientes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    plato_id INTEGER NOT NULL,
    producto_id INTEGER NOT NULL,
    cantidad REAL NOT NULL,
    unidad TEXT DEFAULT 'unidad'
  )''',
  '''CREATE TABLE existencias (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    producto_id INTEGER,
    almacen TEXT NOT NULL,
    cantidad REAL DEFAULT 0,
    unidad TEXT DEFAULT 'unidad'
  )''',
  '''CREATE TABLE movimientos (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    producto_id INTEGER NOT NULL,
    factura_id INTEGER,
    requisicion_id INTEGER,
    venta_id INTEGER,
    venta_sync_uuid TEXT,
    tipo TEXT NOT NULL,
    cantidad REAL NOT NULL,
    cantidad_anterior REAL DEFAULT 0,
    cantidad_nueva REAL DEFAULT 0,
    peso_total REAL DEFAULT 0,
    registrado_por TEXT,
    observaciones TEXT,
    almacen TEXT,
    fecha_movimiento TEXT,
    created_at TEXT
  )''',
  '''CREATE TABLE habitaciones (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    numero TEXT NOT NULL,
    piso TEXT,
    tipo TEXT,
    activo INTEGER DEFAULT 1,
    creado_en TEXT NOT NULL,
    estado TEXT NOT NULL DEFAULT 'libre'
  )''',
  '''CREATE TABLE hosteleria_reservas (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    habitacion_id INTEGER NOT NULL,
    huesped_id INTEGER NOT NULL,
    fecha_inicio TEXT NOT NULL,
    fecha_fin TEXT NOT NULL,
    estado TEXT NOT NULL DEFAULT 'reservada',
    notas TEXT,
    creado_en TEXT,
    updated_at TEXT
  )''',
  '''CREATE TABLE hosteleria_cuentas (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    huesped_id INTEGER NOT NULL,
    reserva_id INTEGER,
    tipo TEXT NOT NULL DEFAULT 'deuda',
    descripcion TEXT NOT NULL,
    monto REAL NOT NULL DEFAULT 0,
    monto_original REAL,
    monto_pendiente REAL,
    pago_id INTEGER,
    referencia TEXT,
    estado TEXT NOT NULL DEFAULT 'pendiente',
    creado_en TEXT,
    pagado_en TEXT
  )''',
  '''CREATE TABLE pos_sesiones (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    usuario_id INTEGER NOT NULL,
    abierta_en TEXT NOT NULL,
    cerrada_en TEXT,
    caja_inicial REAL,
    caja_final REAL,
    sync_uuid TEXT,
    created_at TEXT,
    updated_at TEXT,
    cerrada_por_usuario_id INTEGER,
    origen_apertura TEXT,
    nota_cierre TEXT
  )''',
  '''CREATE TABLE pos_turno_participantes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sesion_id INTEGER NOT NULL,
    usuario_id INTEGER NOT NULL,
    unido_en TEXT NOT NULL,
    ultima_actividad_en TEXT,
    salio_en TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT
  )''',
  '''CREATE TABLE pos_comandas (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sesion_id INTEGER,
    mesa_id INTEGER,
    habitacion_id INTEGER,
    estado TEXT DEFAULT 'abierta',
    total REAL DEFAULT 0,
    items_json TEXT,
    sync_uuid TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT,
    usuario_id INTEGER,
    habitaciones TEXT,
    impresa_en TEXT
  )''',
  '''CREATE TABLE pos_ventas (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    comanda_id INTEGER,
    correlativo INTEGER,
    total REAL DEFAULT 0,
    items_json TEXT,
    mesa_id INTEGER,
    habitacion_id INTEGER,
    usuario_id INTEGER,
    sesion_id INTEGER,
    estado TEXT DEFAULT 'vigente',
    venta_anula_id INTEGER,
    motivo_anulacion TEXT,
    anulada_por TEXT,
    anulada_en TEXT,
    tasa_bs REAL,
    sync_uuid TEXT,
    comanda_sync_uuid TEXT,
    venta_anula_sync_uuid TEXT,
    created_at TEXT NOT NULL,
    updated_at TEXT
  )''',
];

class _Ctx {
  _Ctx(this.db, this.pg, this.posRepo, this.ventasRepo);

  final Database db;
  final PostgresService pg;
  final PosRepository posRepo;
  final PosVentasRepository ventasRepo;

  static Future<_Ctx> crear() async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(':memory:');
    for (final stmt in _ddl) {
      await db.execute(stmt);
    }
    final pg = PostgresService(_SqliteSession(db));
    final now = DateTime.now().toIso8601String();

    await db.insert('usuarios', {
      'id': 5,
      'nombre': 'EMILIO',
      'activo': 1,
      'creado_en': now,
    });
    await db.insert('categorias', {'id': 1, 'nombre': 'Bebidas'});
    await db.insert('categorias', {'id': 2, 'nombre': 'Víveres'});
    await db.insert(
        'platos_categorias', {'id': 10, 'nombre': 'Platos Principales'});
    await db.insert('platos_categorias', {'id': 11, 'nombre': 'Contornos'});

    await db.insert('productos', {
      'id': 101,
      'nombre': 'Cerveza Polar',
      'categoria_id': 1,
      'precio_venta': 5.0,
      'activo': 1,
    });
    for (final p in [
      (103, 'Carne'),
      (104, 'Arroz'),
      (105, 'Plátano'),
    ]) {
      await db.insert('productos', {
        'id': p.$1,
        'nombre': p.$2,
        'categoria_id': 2,
        'precio_venta': 1.0,
        'activo': 1,
      });
    }

    await db.insert('platos', {
      'id': 201,
      'nombre': 'Pabellón',
      'categoria_id': 10,
      'precio_venta': 12.0,
      'activo': 1,
      'tipo': 'plato',
      'lleva_contornos': 1,
    });
    await db.insert('platos', {
      'id': 202,
      'nombre': 'Tajadas',
      'categoria_id': 11,
      'precio_venta': 3.0,
      'activo': 1,
      'tipo': 'contorno',
      'es_contorno': 1,
    });

    await db.insert('plato_ingredientes', {
      'plato_id': 201,
      'producto_id': 103,
      'cantidad': 0.25,
      'unidad': 'kg',
    });
    await db.insert('plato_ingredientes', {
      'plato_id': 201,
      'producto_id': 104,
      'cantidad': 0.15,
      'unidad': 'kg',
    });
    await db.insert('plato_ingredientes', {
      'plato_id': 202,
      'producto_id': 105,
      'cantidad': 0.2,
      'unidad': 'kg',
    });

    for (final e in [
      (101, 50.0),
      (103, 30.0),
      (104, 40.0),
      (105, 25.0),
    ]) {
      await db.insert('existencias', {
        'producto_id': e.$1,
        'almacen': 'restaurante',
        'cantidad': e.$2,
      });
    }

    await db.insert('habitaciones', {
      'id': 10,
      'numero': '05',
      'creado_en': now,
      'estado': 'ocupada',
    });
    await db.insert('hosteleria_reservas', {
      'id': 50,
      'habitacion_id': 10,
      'huesped_id': 7,
      'fecha_inicio': now,
      'fecha_fin': now,
      'estado': 'ocupada',
      'creado_en': now,
    });

    return _Ctx(db, pg, PosRepository(pg), PosVentasRepository(pg));
  }

  Future<void> close() => db.close();

  Future<int> crearSesion({
    required int id,
    required DateTime abiertaEn,
    double cajaInicial = 100,
  }) async {
    final iso = abiertaEn.toIso8601String();
    await db.insert('pos_sesiones', {
      'id': id,
      'usuario_id': 5,
      'abierta_en': iso,
      'caja_inicial': cajaInicial,
      'sync_uuid': 'ses-$id',
      'created_at': iso,
      'updated_at': iso,
    });
    await db.insert('pos_turno_participantes', {
      'sesion_id': id,
      'usuario_id': 5,
      'unido_en': iso,
      'created_at': iso,
      'updated_at': iso,
    });
    return id;
  }

  Future<int> insertarVenta({
    required int sesionId,
    int? comandaId,
    required List<Map<String, dynamic>> items,
    required double total,
    String estado = 'vigente',
    DateTime? createdAt,
  }) {
    return db.insert('pos_ventas', {
      'sesion_id': sesionId,
      'comanda_id': comandaId,
      'total': total,
      'items_json': jsonEncode(items),
      'habitacion_id': 10,
      'usuario_id': 5,
      'estado': estado,
      'created_at': (createdAt ?? DateTime.now()).toIso8601String(),
      'sync_uuid':
          'v-${DateTime.now().microsecondsSinceEpoch}-$sesionId-$total',
    });
  }

  Future<double> stockDe(int productoId) async {
    final rows = await db.rawQuery(
      "SELECT cantidad FROM existencias WHERE producto_id = ? AND almacen = 'restaurante'",
      [productoId],
    );
    return (rows.first['cantidad'] as num).toDouble();
  }
}

Map<String, dynamic> _itemPlato({int cantidad = 1, int tajadas = 1}) => {
      'id': 201,
      'tipo': 'plato',
      'nombre': 'Pabellón',
      'precio': 12.0,
      'cantidad': cantidad,
      if (tajadas > 0) 'contornos': ['Tajadas'],
      if (tajadas > 0) 'contorno_ids': [202],
      if (tajadas > 0) 'contorno_cantidades': [tajadas],
    };

Map<String, dynamic> _itemCerveza(int cantidad) => {
      'id': 101,
      'tipo': 'producto',
      'nombre': 'Cerveza Polar',
      'precio': 5.0,
      'cantidad': cantidad,
    };

Map<String, dynamic> _itemDeuda(int cuentaId, double monto) => {
      'id': -cuentaId,
      'tipo': 'cuenta_pendiente',
      'nombre': 'Consumo POS habitación 10 (comanda #999)',
      'precio': monto,
      'cantidad': 1,
    };

LineaVenta? _lineaDe(CierreCaja c, String nombre) {
  for (final l in c.reporteSimple.lineas) {
    if (l.nombre == nombre) return l;
  }
  return null;
}

DesgloseIngrediente? _ingredienteDe(CierreCaja c, String nombre) {
  for (final d in c.reporteDetallado.desgloses) {
    if (d.ingrediente == nombre) return d;
  }
  return null;
}

void main() {
  group('Cierre de turno POS con cuentas pendientes (consumo vs caja)', () {
    test(
        'turno sin ventas cobradas pero con cuenta pendiente incluye sus ítems, '
        'contornos e ingredientes, sin sumar a la caja y con pos_comandas actualizado',
        () async {
      final ctx = await _Ctx.crear();
      addTearDown(ctx.close);
      final ahora = DateTime.now();
      await ctx.crearSesion(
          id: 1, abiertaEn: ahora.subtract(const Duration(hours: 2)));

      // La comanda ya existía guardada con ítems VIEJOS (1 cerveza) y una deuda
      // integrada previa; el usuario agrega 2 Pabellón con Tajadas y 3 cervezas
      // y pulsa "Dejar como cuenta pendiente" (rama _comandaId != null).
      final comandaId = await ctx.ventasRepo.guardarComanda(
        1,
        [_itemCerveza(1), _itemDeuda(77, 15)],
        20,
        habitacionId: 10,
        usuarioId: 5,
      );

      final consumos = [
        _itemPlato(cantidad: 2, tajadas: 1),
        _itemCerveza(3),
        _itemDeuda(77, 15), // debe ignorarse: ya es deuda en Hostelería
      ];
      final cuentaId = await ctx.ventasRepo.dejarComoCuentaPendiente(
        comandaId: comandaId,
        habitacionId: 10,
        sesionId: 1,
        usuarioId: 5,
        items: consumos,
        total: 54, // con deuda; el repo debe recalcular sin ella
      );
      expect(cuentaId, greaterThan(0));

      // pos_comandas refleja exactamente lo cargado al huésped.
      final comanda = await ctx.ventasRepo.getComanda(comandaId);
      expect(comanda!.estado, 'cerrada');
      expect(comanda.total, closeTo(39, 0.001)); // 2*12 + 3*5
      final guardados = jsonDecode(comanda.itemsJson!) as List;
      expect(guardados, hasLength(2));
      expect(
        guardados.where((e) => e['tipo'] == 'cuenta_pendiente'),
        isEmpty,
      );

      // No se creó fila en pos_ventas, pero el stock SÍ bajó.
      final ventasCount = await ctx.db
          .rawQuery('SELECT COUNT(*) AS c FROM pos_ventas WHERE sesion_id = 1');
      expect(ventasCount.first['c'], 0);
      expect(await ctx.stockDe(101), closeTo(47, 0.001)); // 50 - 3
      expect(await ctx.stockDe(103), closeTo(29.5, 0.001)); // 30 - 2*0.25
      expect(await ctx.stockDe(104), closeTo(39.7, 0.001)); // 40 - 2*0.15
      expect(await ctx.stockDe(105), closeTo(24.6, 0.001)); // 25 - 2*1*0.2

      // La deuda quedó pendiente por $39 (sin la deuda vieja de $15).
      final deudas = await ctx.db.rawQuery(
          'SELECT monto, monto_pendiente, referencia FROM hosteleria_cuentas');
      expect(deudas, hasLength(1));
      expect(deudas.first['monto'], closeTo(39, 0.001));
      expect(deudas.first['referencia'], 'POS-$comandaId');

      // Cierre del turno.
      final cierre = await ctx.posRepo.generarCierre(1);

      // Caja: no entra dinero por deudas no cobradas.
      expect(cierre.totalVentas, 0);
      expect(cierre.cajaInicial, 100);
      expect(cierre.cajaFinal, 100);

      // Reporte simple: incluye los consumos pendientes por categoría.
      expect(_lineaDe(cierre, 'Pabellón')?.cantidad, 2);
      expect(_lineaDe(cierre, 'Pabellón')?.categoria, 'Platos Principales');
      expect(_lineaDe(cierre, 'Cerveza Polar')?.cantidad, 3);
      expect(_lineaDe(cierre, 'Cerveza Polar')?.categoria, 'Bebidas');
      expect(cierre.reporteSimple.lineas, hasLength(2));
      expect(
        cierre.reporteSimple.lineas.map((l) => l.categoria),
        isNot(contains('Sin categoría')),
      );
      expect(cierre.reporteSimple.cuentasPendientes, 1);
      expect(cierre.reporteSimple.montoCuentasPendientes, closeTo(39, 0.001));

      // Contornos servidos (informativo).
      final tajadas = cierre.reporteSimple.contornos
          .where((c) => c.nombre == 'Tajadas')
          .toList();
      expect(tajadas, hasLength(1));
      expect(tajadas.single.cantidad, 2);

      // Desglose por ingrediente: consumo y stock final reales, sin deuda vieja.
      final carne = _ingredienteDe(cierre, 'Carne')!;
      expect(carne.totalConsumido, closeTo(0.5, 0.001));
      expect(carne.stockFinal, closeTo(29.5, 0.001));
      expect(carne.usos, isNotEmpty);
      expect(carne.usos.every((u) => u.plato == 'Pabellón'), isTrue);

      final arroz = _ingredienteDe(cierre, 'Arroz')!;
      expect(arroz.totalConsumido, closeTo(0.3, 0.001));

      final platano = _ingredienteDe(cierre, 'Plátano')!;
      expect(platano.totalConsumido, closeTo(0.4, 0.001));
      expect(platano.stockFinal, closeTo(24.6, 0.001));
      expect(platano.usos.every((u) => u.plato == 'Tajadas'), isTrue);

      final cerveza = _ingredienteDe(cierre, 'Cerveza Polar')!;
      expect(cerveza.totalConsumido, closeTo(3, 0.001));
      expect(cerveza.stockFinal, closeTo(47, 0.001));

      expect(_ingredienteDe(cierre, 'Producto #-77'), isNull);

      // Textos de WhatsApp: incluyen el consumo y nota explicativa, sin montos $.
      final textoSimple = reporteSimpleTexto(cierre);
      expect(textoSimple, contains('PLATOS PRINCIPALES'));
      expect(textoSimple, contains('*Pabellón*: 2'));
      expect(textoSimple, contains('*Cerveza Polar*: 3'));
      expect(textoSimple, contains('Tajadas: 2'));
      expect(textoSimple, contains('CUENTAS PENDIENTES'));
      expect(textoSimple, contains('no suman a la caja'));
      expect(textoSimple, isNot(contains(r'$')));

      final textoDetallado = reporteDetalladoTexto(cierre);
      expect(textoDetallado, contains('CUENTAS PENDIENTES'));
      expect(textoDetallado, contains('Total consumido: 0.5'));
      expect(textoDetallado, contains('Stock final:     29.5'));
      expect(textoDetallado, isNot(contains(r'$')));
    });

    test(
        'turno con ventas cobradas y cuentas pendientes suma ambas en consumo '
        'sin duplicar, ignora ventas anuladas y caja solo suma lo cobrado',
        () async {
      final ctx = await _Ctx.crear();
      addTearDown(ctx.close);
      final ahora = DateTime.now();
      await ctx.crearSesion(
          id: 2, abiertaEn: ahora.subtract(const Duration(hours: 3)));

      // Venta cobrada vigente: 1 Pabellón con 1 Tajadas + 2 Cervezas = $22.
      await ctx.insertarVenta(
        sesionId: 2,
        items: [_itemPlato(cantidad: 1), _itemCerveza(2)],
        total: 22,
      );
      // Venta ANULADA: no debe contar ni en caja ni en consumo.
      await ctx.insertarVenta(
        sesionId: 2,
        items: [_itemCerveza(10)],
        total: 50,
        estado: 'anulada',
      );

      final comandaId = await ctx.ventasRepo.guardarComanda(
        2,
        [_itemPlato(cantidad: 3, tajadas: 2)],
        36,
        habitacionId: 10,
        usuarioId: 5,
      );
      await ctx.ventasRepo.dejarComoCuentaPendiente(
        comandaId: comandaId,
        habitacionId: 10,
        sesionId: 2,
        usuarioId: 5,
        items: [_itemPlato(cantidad: 3, tajadas: 2), _itemCerveza(1)],
        total: 41,
      );

      final cierre = await ctx.posRepo.generarCierre(2);

      // Caja: únicamente la venta vigente ($22).
      expect(cierre.totalVentas, closeTo(22, 0.001));
      expect(cierre.cajaFinal, closeTo(122, 0.001));

      // Consumo: cobrado + pendiente (sin la anulada).
      expect(_lineaDe(cierre, 'Pabellón')?.cantidad, 4); // 1 + 3
      expect(_lineaDe(cierre, 'Cerveza Polar')?.cantidad, 3); // 2 + 1 (no 10)
      expect(cierre.reporteSimple.cuentasPendientes, 1);
      expect(cierre.reporteSimple.montoCuentasPendientes, closeTo(41, 0.001));

      final tajadas = cierre.reporteSimple.contornos
          .singleWhere((c) => c.nombre == 'Tajadas');
      expect(tajadas.cantidad, closeTo(7, 0.001)); // 1*1 + 3*2

      expect(_ingredienteDe(cierre, 'Carne')!.totalConsumido,
          closeTo(1.0, 0.001)); // 4*0.25
      expect(_ingredienteDe(cierre, 'Plátano')!.totalConsumido,
          closeTo(1.4, 0.001)); // 7*0.2
      expect(_ingredienteDe(cierre, 'Cerveza Polar')!.totalConsumido,
          closeTo(3, 0.001));
    });

    test(
        'cobro posterior con ítems tipo cuenta_pendiente en pos_ventas no vuelve '
        'a sumar su consumo ni genera líneas/ingredientes fantasma, pero sí entra a caja',
        () async {
      final ctx = await _Ctx.crear();
      addTearDown(ctx.close);
      final ahora = DateTime.now();
      // Turno 1: quedó pendiente ayer (hace 26 horas, fuera de la franja).
      await ctx.crearSesion(
          id: 1, abiertaEn: ahora.subtract(const Duration(hours: 30)));
      await ctx.crearSesion(
          id: 2,
          abiertaEn: ahora.subtract(const Duration(hours: 1)),
          cajaInicial: 20);

      // Turno 2 cobra una deuda vieja integrada + 1 cerveza nueva, y además
      // solo cobra deuda vieja en una segunda venta.
      await ctx.insertarVenta(
        sesionId: 2,
        items: [_itemDeuda(900, 39), _itemCerveza(1)],
        total: 44,
      );
      await ctx.insertarVenta(
        sesionId: 2,
        items: [_itemDeuda(901, 60)],
        total: 60,
      );

      final cierre = await ctx.posRepo.generarCierre(2);

      // El dinero cobrado SÍ entra en caja.
      expect(cierre.totalVentas, closeTo(104, 0.001));
      expect(cierre.cajaFinal, closeTo(124, 0.001));

      // El consumo cobrado como deuda NO se vuelve a contar: solo la cerveza nueva.
      expect(cierre.reporteSimple.lineas, hasLength(1));
      expect(_lineaDe(cierre, 'Cerveza Polar')?.cantidad, 1);
      expect(_lineaDe(cierre, 'Pabellón'), isNull);
      expect(cierre.reporteSimple.contornos, isEmpty);
      expect(cierre.reporteSimple.cuentasPendientes, 0);

      expect(cierre.reporteDetallado.desgloses, hasLength(1));
      expect(cierre.reporteDetallado.desgloses.single.ingrediente,
          'Cerveza Polar');
      expect(cierre.reporteDetallado.desgloses.single.totalConsumido,
          closeTo(1, 0.001));

      // Caso límite: un turno que SOLO cobra deudas viejas (sin consumo nuevo)
      // no debe generar líneas ni desglose fantasma aunque tenga ventas vigentes.
      await ctx.crearSesion(
          id: 3,
          abiertaEn: ahora.subtract(const Duration(hours: 1)),
          cajaInicial: 0);
      await ctx.insertarVenta(
        sesionId: 3,
        items: [_itemDeuda(902, 50)],
        total: 50,
      );
      final cierreSoloDeudas = await ctx.posRepo.generarCierre(3);
      expect(cierreSoloDeudas.totalVentas, 50);
      expect(cierreSoloDeudas.reporteSimple.lineas, isEmpty);
      expect(cierreSoloDeudas.reporteDetallado.desgloses, isEmpty);
    });

    test(
        'no incluye cuentas pendientes de otro turno (fuera de la franja horaria)',
        () async {
      final ctx = await _Ctx.crear();
      addTearDown(ctx.close);
      final ahora = DateTime.now();

      // Deuda creada hace 5 horas (turno anterior), con comanda cerrada.
      final comandaVieja = await ctx.db.insert('pos_comandas', {
        'sesion_id': 99,
        'habitacion_id': 10,
        'estado': 'cerrada',
        'total': 24.0,
        'items_json': jsonEncode([_itemPlato(cantidad: 2)]),
        'created_at':
            ahora.subtract(const Duration(hours: 5)).toIso8601String(),
      });
      await ctx.db.insert('hosteleria_cuentas', {
        'huesped_id': 7,
        'reserva_id': 50,
        'tipo': 'deuda',
        'descripcion': 'Consumo POS habitación 10 (comanda #$comandaVieja)',
        'monto': 24.0,
        'monto_original': 24.0,
        'monto_pendiente': 24.0,
        'referencia': 'POS-$comandaVieja',
        'estado': 'pendiente',
        'creado_en': ahora.subtract(const Duration(hours: 5)).toIso8601String(),
      });

      // Turno actual abierto hace 2 horas, sin consumos propios.
      await ctx.crearSesion(
          id: 2, abiertaEn: ahora.subtract(const Duration(hours: 2)));
      final cierre = await ctx.posRepo.generarCierre(2);
      expect(cierre.reporteSimple.lineas, isEmpty);
      expect(cierre.reporteDetallado.desgloses, isEmpty);
      expect(cierre.reporteSimple.cuentasPendientes, 0);
    });

    test(
        'si la cuenta pendiente se cobra desde Hostelería antes del cierre, '
        'su consumo sigue perteneciendo al turno en que salió el stock',
        () async {
      final ctx = await _Ctx.crear();
      addTearDown(ctx.close);
      final ahora = DateTime.now();
      await ctx.crearSesion(
          id: 1, abiertaEn: ahora.subtract(const Duration(hours: 2)));

      final comandaId = await ctx.ventasRepo.guardarComanda(
        1,
        [_itemPlato(cantidad: 1)],
        12,
        habitacionId: 10,
        usuarioId: 5,
      );
      final cuentaId = await ctx.ventasRepo.dejarComoCuentaPendiente(
        comandaId: comandaId,
        habitacionId: 10,
        sesionId: 1,
        usuarioId: 5,
        items: [_itemPlato(cantidad: 1)],
        total: 12,
      );

      // Se cobra desde Hostelería: cambia monto a 0, estado pagada y
      // sobrescribe referencia con la del pago (no queda 'POS-<id>').
      await ctx.db.update(
        'hosteleria_cuentas',
        {
          'monto': 0.0,
          'monto_pendiente': 0.0,
          'estado': 'pagada',
          'pagado_en': DateTime.now().toIso8601String(),
          'referencia': 'PAGO-555',
        },
        where: 'id = ?',
        whereArgs: [cuentaId],
      );

      final cierre = await ctx.posRepo.generarCierre(1);
      expect(cierre.totalVentas, 0); // POS no recibió ese dinero en su caja
      expect(_lineaDe(cierre, 'Pabellón')?.cantidad, 1);
      expect(cierre.reporteSimple.cuentasPendientes, 1);
      expect(_ingredienteDe(cierre, 'Carne')!.totalConsumido,
          closeTo(0.25, 0.001));
    });

    test(
        'si la comanda pendiente se devuelve (reabre) no se cuenta como pendiente, '
        'y al cobrarse después cuenta una sola vez desde pos_ventas', () async {
      final ctx = await _Ctx.crear();
      addTearDown(ctx.close);
      final ahora = DateTime.now();
      await ctx.crearSesion(
          id: 1, abiertaEn: ahora.subtract(const Duration(hours: 2)));

      final comandaId = await ctx.ventasRepo.guardarComanda(
        1,
        [_itemPlato(cantidad: 2)],
        24,
        habitacionId: 10,
        usuarioId: 5,
      );
      await ctx.ventasRepo.dejarComoCuentaPendiente(
        comandaId: comandaId,
        habitacionId: 10,
        sesionId: 1,
        usuarioId: 5,
        items: [_itemPlato(cantidad: 2)],
        total: 24,
      );

      // Devolución: reabre la comanda (estado abierta).
      await ctx.ventasRepo.reabrirComanda(comandaId);
      final cierreConComandaAbierta = await ctx.posRepo.generarCierre(1);
      expect(cierreConComandaAbierta.reporteSimple.lineas, isEmpty);
      expect(cierreConComandaAbierta.reporteDetallado.desgloses, isEmpty);

      // Se cobra en el POS (pos_ventas vigente ligada a la misma comanda) y
      // queda cerrada de nuevo. Debe contar UNA sola vez (desde pos_ventas).
      await ctx.insertarVenta(
        sesionId: 1,
        comandaId: comandaId,
        items: [_itemPlato(cantidad: 2)],
        total: 24,
      );
      await ctx.db.update(
        'pos_comandas',
        {'estado': 'cerrada', 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?',
        whereArgs: [comandaId],
      );
      final cierreTrasCobro = await ctx.posRepo.generarCierre(1);
      expect(_lineaDe(cierreTrasCobro, 'Pabellón')?.cantidad, 2);
      expect(cierreTrasCobro.reporteSimple.cuentasPendientes, 0);
      expect(_ingredienteDe(cierreTrasCobro, 'Carne')!.totalConsumido,
          closeTo(0.5, 0.001));
    });

    test(
        'si la comanda pendiente se deja en el turno y se cobra en el POS después, '
        'no se duplica en su propio turno ni vuelve a contarse al integrar la deuda',
        () async {
      final ctx = await _Ctx.crear();
      addTearDown(ctx.close);
      final ahora = DateTime.now();
      await ctx.crearSesion(
          id: 1, abiertaEn: ahora.subtract(const Duration(hours: 3)));

      final comandaId = await ctx.ventasRepo.guardarComanda(
        1,
        [_itemPlato(cantidad: 1)],
        12,
        habitacionId: 10,
        usuarioId: 5,
      );
      await ctx.ventasRepo.dejarComoCuentaPendiente(
        comandaId: comandaId,
        habitacionId: 10,
        sesionId: 1,
        usuarioId: 5,
        items: [_itemPlato(cantidad: 1)],
        total: 12,
      );

      // Mismo turno: luego se cobra por POS (crea pos_ventas con comanda_id
      // original). El helper de pendientes debe excluirla porque ya está en ventas.
      await ctx.insertarVenta(
        sesionId: 1,
        comandaId: comandaId,
        items: [_itemPlato(cantidad: 1)],
        total: 12,
      );
      final cierre = await ctx.posRepo.generarCierre(1);
      expect(_lineaDe(cierre, 'Pabellón')?.cantidad, 1);
      expect(cierre.reporteSimple.cuentasPendientes, 0);
      expect(cierre.totalVentas, 12);
      expect(cierre.cajaFinal, 112);
    });

    test(
        'ReporteSimple serializa cuentas pendientes y tolera JSON de cierres viejos',
        () {
      const nuevo = ReporteSimple(
        lineas: [
          LineaVenta(
              nombre: 'Pabellón',
              categoria: 'Platos',
              cantidad: 2,
              precioUnitario: 12,
              total: 24),
        ],
        totalGeneral: 24,
        contornos: [ResumenContorno(nombre: 'Tajadas', cantidad: 2)],
        cuentasPendientes: 1,
        montoCuentasPendientes: 24,
      );
      final json = nuevo.toJson();
      expect(json['cuentas_pendientes'], 1);
      expect(json['monto_cuentas_pendientes'], 24.0);

      final restaurado = ReporteSimple.fromJson(json);
      expect(restaurado.cuentasPendientes, 1);
      expect(restaurado.montoCuentasPendientes, 24.0);
      expect(restaurado.lineas.single.cantidad, 2);

      // Cierre viejo sin esas claves en JSON.
      final viejoJson = Map<String, dynamic>.from(json)
        ..remove('cuentas_pendientes')
        ..remove('monto_cuentas_pendientes');
      final viejo = ReporteSimple.fromJson(viejoJson);
      expect(viejo.cuentasPendientes, 0);
      expect(viejo.montoCuentasPendientes, 0);
      // Sin cuentas pendientes no se emiten las claves nuevas.
      expect(viejo.toJson().containsKey('cuentas_pendientes'), isFalse);

      // CierreCaja completo ida y vuelta conserva los campos.
      const cierre = CierreCaja(
        sesionId: 1,
        usuarioId: 5,
        usuarioNombre: 'EMILIO',
        abiertaEn: '2026-12-29T08:00:00.000',
        cerradaEn: '2026-12-29T16:00:00.000',
        cajaInicial: 100,
        totalVentas: 0,
        cajaFinal: 100,
        reporteSimple: nuevo,
        reporteDetallado: ReporteDetallado(desgloses: []),
        syncUuid: 'u-1',
      );
      final c2 = CierreCaja.fromJson(cierre.toJson());
      expect(c2.reporteSimple.cuentasPendientes, 1);
      expect(c2.reporteSimple.montoCuentasPendientes, 24.0);
    });

    testWidgets(
        'ReporteSimpleView aclara el consumo de cuentas pendientes y separa su valor de caja',
        (tester) async {
      const conPendientes = ReporteSimple(
        lineas: [
          LineaVenta(
              nombre: 'Pabellón',
              categoria: 'Platos Principales',
              cantidad: 3,
              precioUnitario: 12,
              total: 36),
        ],
        totalGeneral: 36,
        cuentasPendientes: 1,
        montoCuentasPendientes: 12,
      );
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
              child: ReporteSimpleView(reporte: conPendientes)),
        ),
      ));
      expect(
        find.textContaining('comanda(s) dejadas como cuenta pendiente'),
        findsOneWidget,
      );
      expect(find.text('Valor cobrado en caja'), findsOneWidget);
      expect(find.text('Cuentas pendientes (1)'), findsOneWidget);
      expect(find.text('TOTAL GENERAL'), findsOneWidget);

      const sinPendientes = ReporteSimple(
        lineas: [
          LineaVenta(
              nombre: 'Cerveza',
              categoria: 'Bebidas',
              cantidad: 2,
              precioUnitario: 5,
              total: 10),
        ],
        totalGeneral: 10,
      );
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
              child: ReporteSimpleView(reporte: sinPendientes)),
        ),
      ));
      expect(
        find.textContaining('comanda(s) dejadas como cuenta pendiente'),
        findsNothing,
      );
      expect(find.text('Valor cobrado en caja'), findsNothing);
    });
  });
}
