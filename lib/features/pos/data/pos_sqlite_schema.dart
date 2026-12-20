/// Esquema SQL del módulo POS para SQLite.
///
/// Se ejecuta al crear la base de datos local (`.db` junto al ejecutable).
/// Incluye las tablas necesarias para que el POS funcione de forma
/// autónoma sin tocar PostgreSQL.
///
/// Los datos maestros (habitaciones, tipos_habitacion, productos, etc.)
/// se importan desde PostgreSQL si está disponible, o se dejan vacíos
/// para que el usuario los configure desde la pantalla de Configuración.
final List<String> posSqliteSchema = [
  // -------------------------------------------------------------------
  // Tablas maestras del POS
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS usuarios (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      pin_hash TEXT,
      es_admin INTEGER DEFAULT 0,
      es_desarrollador INTEGER DEFAULT 0,
      puede_cobrar INTEGER DEFAULT 0,
      puede_cerrar_turno INTEGER DEFAULT 0,
      modulos TEXT,
      creado_en TEXT,
      updated_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS pos_settings (
      key TEXT PRIMARY KEY,
      value TEXT,
      updated_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS pos_mesas (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      numero TEXT NOT NULL,
      nombre TEXT,
      zona TEXT,
      activo INTEGER DEFAULT 1,
      creado_en TEXT,
      updated_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS pos_comandas (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sesion_id INTEGER,
      mesa_id INTEGER,
      habitacion_id INTEGER,
      habitaciones TEXT,
      estado TEXT DEFAULT 'abierta',
      total REAL DEFAULT 0,
      items_json TEXT,
      sync_uuid TEXT,
      impresa_en TEXT,
      created_at TEXT,
      updated_at TEXT,
      FOREIGN KEY (sesion_id) REFERENCES pos_sesiones(id),
      FOREIGN KEY (mesa_id) REFERENCES pos_mesas(id)
  );
  ''',
  // -------------------------------------------------------------------
  // Ventas y movimientos de inventario
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS pos_ventas (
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
      created_at TEXT,
      updated_at TEXT,
      FOREIGN KEY (comanda_id) REFERENCES pos_comandas(id),
      FOREIGN KEY (sesion_id) REFERENCES pos_sesiones(id),
      FOREIGN KEY (mesa_id) REFERENCES pos_mesas(id)
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS movimientos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      producto_id INTEGER,
      venta_id INTEGER,
      venta_sync_uuid TEXT,
      tipo TEXT,
      cantidad REAL DEFAULT 0,
      cantidad_anterior REAL DEFAULT 0,
      cantidad_nueva REAL DEFAULT 0,
      peso_total REAL DEFAULT 0,
      registrado_por TEXT,
      observaciones TEXT,
      almacen TEXT DEFAULT 'principal',
      fecha_movimiento TEXT,
      created_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS existencias (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      producto_id INTEGER NOT NULL,
      almacen TEXT NOT NULL DEFAULT 'principal',
      cantidad REAL DEFAULT 0,
      created_at TEXT,
      updated_at TEXT,
      UNIQUE(producto_id, almacen)
  );
  ''',
  // -------------------------------------------------------------------
  // Catálogos (productos, platos, categorías, contornos)
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS categorias (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      color TEXT DEFAULT '#FF6F00',
      activo INTEGER DEFAULT 1,
      creado_en TEXT,
      updated_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS platos_categorias (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      color TEXT DEFAULT '#FF6F00',
      activo INTEGER DEFAULT 1,
      categoria_padre_id INTEGER,
      pos_categoria_padre_id INTEGER,
      plato_categoria_padre_id INTEGER,
      creado_en TEXT,
      updated_at TEXT
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS platos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      categoria_id INTEGER NOT NULL,
      precio_venta REAL DEFAULT 0,
      activo INTEGER DEFAULT 1,
      es_contorno INTEGER DEFAULT 0,
      lleva_contornos INTEGER DEFAULT 0,
      tipo TEXT DEFAULT 'plato',
      creado_en TEXT,
      updated_at TEXT,
      FOREIGN KEY (categoria_id) REFERENCES platos_categorias(id)
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS plato_ingredientes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      plato_id INTEGER NOT NULL,
      producto_id INTEGER NOT NULL,
      cantidad REAL DEFAULT 0,
      unidad TEXT DEFAULT 'unidad',
      FOREIGN KEY (plato_id) REFERENCES platos(id),
      FOREIGN KEY (producto_id) REFERENCES productos(id)
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS productos (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      nombre TEXT NOT NULL,
      categoria_id INTEGER,
      precio_venta REAL DEFAULT 0,
      activo INTEGER DEFAULT 1,
      creado_en TEXT,
      updated_at TEXT,
      FOREIGN KEY (categoria_id) REFERENCES categorias(id)
  );
  ''',
  // -------------------------------------------------------------------
  // Sesiones y turnos del POS
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS pos_sesiones (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      usuario_id INTEGER NOT NULL,
      abierta_en TEXT,
      cerrada_en TEXT,
      caja_inicial REAL DEFAULT 0,
      caja_final REAL,
      sync_uuid TEXT,
      FOREIGN KEY (usuario_id) REFERENCES usuarios(id)
  );
  ''',
  '''
  CREATE TABLE IF NOT EXISTS pos_turno_participantes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sesion_id INTEGER NOT NULL,
      usuario_id INTEGER NOT NULL,
      creado_en TEXT,
      FOREIGN KEY (sesion_id) REFERENCES pos_sesiones(id),
      FOREIGN KEY (usuario_id) REFERENCES usuarios(id)
  );
  ''',
  // -------------------------------------------------------------------
  // Cierres de caja
  // -------------------------------------------------------------------
  '''
  CREATE TABLE IF NOT EXISTS pos_cierres (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sesion_id INTEGER NOT NULL,
      total_ventas REAL DEFAULT 0,
      cantidad_ventas INTEGER DEFAULT 0,
      caja_inicial REAL DEFAULT 0,
      caja_final REAL DEFAULT 0,
      creado_en TEXT,
      FOREIGN KEY (sesion_id) REFERENCES pos_sesiones(id)
  );
  ''',
];
