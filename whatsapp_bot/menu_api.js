/**
 * API del menú web (QR) + bandeja de pedidos.
 * - Público: catálogo, config, crear pedido, consultar estado, reportar pago.
 * - Admin (x-auth-token, aplicado por server.js): listar/gestionar pedidos.
 *
 * No confía en precios del cliente: recalcula total desde BD.
 */
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const METODOS = new Set(['pago_movil', 'binance', 'pv_caja', 'otros']);
const OTROS_WHATSAPP_KEY = 'menu_otros_pagos_whatsapp';
const ORIGENES = new Set(['mesa', 'habitacion', 'pickup']);

function normText(v, max = 120) {
  return String(v ?? '').trim().slice(0, max);
}

function toInt(v) {
  const n = Number(v);
  return Number.isFinite(n) ? Math.trunc(n) : null;
}

function toNum(v) {
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
}

function hmacMesa(mesaId, secret) {
  return crypto
    .createHmac('sha256', String(secret))
    .update(`mesa:${mesaId}`)
    .digest('hex')
    .slice(0, 24);
}

function firmaMesaValida(mesaId, token, secret) {
  if (!mesaId || !token || !secret) return false;
  const esperado = hmacMesa(mesaId, secret);
  try {
    return crypto.timingSafeEqual(Buffer.from(String(token)), Buffer.from(esperado));
  } catch {
    return false;
  }
}

function parseJsonMaybe(v, fallback) {
  if (v == null) return fallback;
  if (typeof v === 'object') return v;
  try { return JSON.parse(String(v)); } catch { return fallback; }
}

function normalizarCuentasPagoMovil(raw) {
  const arr = Array.isArray(raw) ? raw : parseJsonMaybe(raw, []);
  const out = [];
  if (!Array.isArray(arr)) return out;
  for (const c of arr) {
    if (!c || typeof c !== 'object') continue;
    const banco = normText(c.banco, 80);
    const telefono = normText(c.telefono, 40);
    const cedula = normText(c.cedula || c.rif || c.documento, 40);
    const titular = normText(c.titular || c.nombre, 120);
    if (!banco && !telefono && !cedula && !titular) continue;
    out.push({ banco, telefono, cedula, titular });
  }
  return out;
}

async function getSetting(pool, key) {
  const r = await pool.query('SELECT value FROM pos_settings WHERE key = $1 LIMIT 1', [key]);
  return r.rows.length ? r.rows[0].value : null;
}

async function getTasa(pool) {
  const v = await getSetting(pool, 'tasa_cambio');
  const n = Number.parseFloat(v ?? '');
  return Number.isFinite(n) && n > 0 ? n : null;
}

/// Accepta una URL (https://wa.me/58..., https://chat.whatsapp.com/...)
/// o un teléfono suelto y devuelve la base a la que se le añade ?text=.
function normalizarWhatsappPago(raw) {
  const s = normText(raw, 300);
  if (!s) return null;
  if (/^https?:\/\//i.test(s)) {
    try {
      const u = new URL(s);
      if (!/^wa\.me$|^api\.whatsapp\.com$/i.test(u.hostname) &&
          !/whatsapp\.com$/i.test(u.hostname)) return null;
      u.search = '';
      u.hash = '';
      return u.toString().replace(/\/$/, '');
    } catch { return null; }
  }
  const digits = s.replace(/\D/g, '');
  if (digits.length < 8 || digits.length > 18) return null;
  return `https://wa.me/${digits}`;
}

async function getConfig(pool) {
  const tasa = await getTasa(pool);
  const rawPm = await getSetting(pool, 'menu_pago_movil_cuentas');
  const pagoMovil = normalizarCuentasPagoMovil(rawPm);
  const whatsappOtros = normalizarWhatsappPago(await getSetting(pool, OTROS_WHATSAPP_KEY));
  const nombreNegocio = normText(await getSetting(pool, 'nombre_negocio'), 120) || null;
  return {
    ok: true,
    nombre_negocio: nombreNegocio,
    tasa_bcv: tasa,
    metodos_pago: {
      pago_movil: { habilitado: pagoMovil.length > 0, cuentas: pagoMovil },
      binance: { habilitado: false, pendiente: true, mensaje: 'Binance Pay: pendiente de implementación.' },
      pv_caja: { habilitado: true },
      otros: { habilitado: !!whatsappOtros, whatsapp_url: whatsappOtros },
    },
  };
}

async function getCatalogo(pool) {
  const categorias = (await pool.query(
    `SELECT id, nombre, descripcion, imagen, color
       FROM categorias
      WHERE activo = true AND visible_en_pos = true
      ORDER BY nombre`
  )).rows;

  const productos = (await pool.query(
    `SELECT id, nombre, descripcion, codigo, categoria_id, precio_venta, unidad_medida,
            es_pesable, stock_actual
       FROM productos
      WHERE activo = true AND tipo = 'Productos para la venta'
      ORDER BY nombre`
  )).rows.map((p) => ({
    id: p.id,
    tipo: 'producto',
    nombre: p.nombre,
    descripcion: p.descripcion,
    codigo: p.codigo,
    categoria_id: p.categoria_id,
    precio: Number(p.precio_venta) || 0,
    unidad_medida: p.unidad_medida || 'unidad',
    es_pesable: !!p.es_pesable,
    disponible: (Number(p.stock_actual) || 0) > 0 || !!p.es_pesable,
  }));

  const platos = (await pool.query(
    `SELECT id, nombre, categoria_id, precio_venta, es_contorno, lleva_contornos, imagen_url
       FROM platos
      WHERE activo = 1
      ORDER BY nombre`
  )).rows;

  const subcategorias = (await pool.query(
    `SELECT id, nombre, categoria_padre_id, plato_categoria_padre_id, color
       FROM platos_categorias
      WHERE activo = 1
      ORDER BY nombre`
  )).rows;

  const contornos = (await pool.query(
    `SELECT plato_id, contorno_id, max_seleccionar
       FROM plato_contornos`
  )).rows;

  const contornoSet = new Set(contornos.map((c) => Number(c.contorno_id)));
  const platosOut = [];
  const contornosOut = [];
  for (const p of platos) {
    const base = {
      id: p.id,
      tipo: 'plato',
      nombre: p.nombre,
      categoria_id: p.categoria_id,
      precio: Number(p.precio_venta) || 0,
      lleva_contornos: !!p.lleva_contornos,
      es_contorno: !!p.es_contorno,
      imagen_url: p.imagen_url,
    };
    if (p.es_contorno || contornoSet.has(Number(p.id))) contornosOut.push(base);
    if (!p.es_contorno) platosOut.push(base);
  }

  return {
    ok: true,
    categorias,
    productos,
    platos: platosOut,
    contornos: contornosOut,
    subcategorias,
    contornos_rel: contornos.map((c) => ({
      plato_id: Number(c.plato_id),
      contorno_id: Number(c.contorno_id),
      max_seleccionar: Number(c.max_seleccionar) || 1,
    })),
  };
}

async function getMesas(pool) {
  const r = await pool.query(
    `SELECT id, numero, nombre, zona FROM pos_mesas WHERE activo = 1 ORDER BY numero`
  );
  return { ok: true, mesas: r.rows };
}

async function getHabitaciones(pool) {
  const r = await pool.query(
    `SELECT h.id, h.numero, h.piso, COALESCE(t.nombre, h.tipo) AS tipo
       FROM habitaciones h
       LEFT JOIN tipos_habitacion t ON t.id = h.tipo_id
      WHERE h.activo = 1
      ORDER BY h.numero`
  );
  return { ok: true, habitaciones: r.rows };
}

async function cargarMapaPrecios(pool) {
  const productos = (await pool.query(
    `SELECT id, nombre, precio_venta, activo, tipo FROM productos WHERE activo = true`
  )).rows;
  const platos = (await pool.query(
    `SELECT id, nombre, precio_venta, activo, es_contorno, lleva_contornos FROM platos WHERE activo = 1`
  )).rows;
  const prod = new Map();
  for (const p of productos) {
    prod.set(Number(p.id), {
      id: Number(p.id),
      nombre: p.nombre,
      precio: Number(p.precio_venta) || 0,
      tipo: p.tipo,
    });
  }
  const pla = new Map();
  for (const p of platos) {
    pla.set(Number(p.id), {
      id: Number(p.id),
      nombre: p.nombre,
      precio: Number(p.precio_venta) || 0,
      es_contorno: !!p.es_contorno,
      lleva_contornos: !!p.lleva_contornos,
    });
  }
  const rel = (await pool.query(
    `SELECT plato_id, contorno_id, max_seleccionar FROM plato_contornos`
  )).rows;
  const contornosPorPlato = new Map();
  for (const r of rel) {
    const pid = Number(r.plato_id);
    const arr = contornosPorPlato.get(pid) || [];
    arr.push({ contorno_id: Number(r.contorno_id), max: Number(r.max_seleccionar) || 1 });
    contornosPorPlato.set(pid, arr);
  }
  return { productos: prod, platos: pla, contornosPorPlato };
}

function construirItemsPedido(itemsIn, mapas) {
  if (!Array.isArray(itemsIn) || itemsIn.length === 0) {
    throw Object.assign(new Error('El carrito está vacío.'), { status: 400 });
  }
  if (itemsIn.length > 100) {
    throw Object.assign(new Error('Demasiados ítems.'), { status: 400 });
  }
  const items = [];
  let total = 0;

  for (const raw of itemsIn) {
    if (!raw || typeof raw !== 'object') continue;
    const tipo = normText(raw.tipo, 20).toLowerCase();
    const id = toInt(raw.id);
    const cantidad = Math.max(1, Math.min(99, toInt(raw.cantidad) || 1));
    if (!id || !['producto', 'plato'].includes(tipo)) {
      throw Object.assign(new Error('Ítem inválido.'), { status: 400 });
    }

    if (tipo === 'producto') {
      const p = mapas.productos.get(id);
      if (!p || p.tipo !== 'Productos para la venta') {
        throw Object.assign(new Error('Producto no disponible.'), { status: 400 });
      }
      const precio = Number(p.precio) || 0;
      items.push({ id, tipo: 'producto', nombre: p.nombre, precio, cantidad });
      total += precio * cantidad;
      continue;
    }

    const pl = mapas.platos.get(id);
    if (!pl || pl.es_contorno) {
      throw Object.assign(new Error('Plato no disponible.'), { status: 400 });
    }
    const precio = Number(pl.precio) || 0;

    let contornos = [];
    const req = mapas.contornosPorPlato.get(id) || [];
    if (pl.lleva_contornos && req.length > 0) {
      const inCont = Array.isArray(raw.contornos) ? raw.contornos : [];
      // inCont: [{id, cantidad}] o ids
      const elegidos = [];
      for (const c of inCont) {
        const cid = toInt(typeof c === 'object' ? c.id : c);
        const ccant = Math.max(1, Math.min(10, toInt(typeof c === 'object' ? (c.cantidad ?? c.qty) : 1) || 1));
        if (!cid) continue;
        const regla = req.find((r) => r.contorno_id === cid);
        if (!regla) continue; // ignorar contorno no permitido
        const cpl = mapas.platos.get(cid);
        if (!cpl) continue;
        elegidos.push({ id: cid, nombre: cpl.nombre, cantidad: Math.min(ccant, Math.max(1, regla.max)) });
      }
      // exigir al menos 1 contorno cuando lleva_contornos
      if (elegidos.length === 0) {
        throw Object.assign(new Error(`"${pl.nombre}" requiere seleccionar contornos.`), { status: 400 });
      }
      // respetar max total por regla simple: limitar suma total a suma de max
      const maxTotal = req.reduce((s, r) => s + Math.max(1, r.max), 0);
      let usados = 0;
      for (const e of elegidos) {
        const take = Math.max(0, Math.min(e.cantidad, maxTotal - usados));
        if (take <= 0) break;
        contornos.push({ id: e.id, nombre: e.nombre, cantidad: take });
        usados += take;
      }
      if (contornos.length === 0) {
        throw Object.assign(new Error(`"${pl.nombre}" requiere seleccionar contornos.`), { status: 400 });
      }
    }

    items.push({
      id,
      tipo: 'plato',
      nombre: pl.nombre,
      precio,
      cantidad,
      contornos,
    });
    total += precio * cantidad;
  }

  if (items.length === 0) {
    throw Object.assign(new Error('El carrito está vacío.'), { status: 400 });
  }
  return { items, total: Math.round(total * 100) / 100 };
}

async function crearPedido(pool, body, { notificar, secretMesa }) {
  const origen = normText(body?.origen, 20).toLowerCase();
  if (!ORIGENES.has(origen)) {
    throw Object.assign(new Error('Origen inválido.'), { status: 400 });
  }
  const clienteNombre = normText(body?.cliente_nombre || body?.nombre, 120);
  const clienteTelefono = normText(body?.cliente_telefono || body?.telefono, 40);
  const nota = normText(body?.nota ?? body?.nota_cliente, 500) || null;
  if (!clienteNombre) throw Object.assign(new Error('El nombre es obligatorio.'), { status: 400 });
  if (!clienteTelefono) throw Object.assign(new Error('El teléfono es obligatorio.'), { status: 400 });

  let metodoPago = normText(body?.metodo_pago, 30).toLowerCase();
  if (!METODOS.has(metodoPago)) {
    throw Object.assign(new Error('Método de pago inválido.'), { status: 400 });
  }
  // `otros` se coordina por WhatsApp: se guarda como pv_caja (CHECK de la BD)
  // con marca en pago_detalle para que el POS muestre "Otros métodos de pago".
  let pagoDetalle = null;
  if (metodoPago === 'otros') {
    const wa = normalizarWhatsappPago(await getSetting(pool, OTROS_WHATSAPP_KEY));
    if (!wa) throw Object.assign(new Error('Otros métodos de pago aún no está configurado.'), { status: 400 });
    pagoDetalle = { metodo_web: 'otros', whatsapp_url: wa };
    metodoPago = 'pv_caja';
  }

  let mesaId = null;
  let habitacionId = null;
  if (origen === 'mesa') {
    mesaId = toInt(body?.mesa_id);
    if (!mesaId) throw Object.assign(new Error('Mesa inválida.'), { status: 400 });
    const ok = (await pool.query('SELECT id FROM pos_mesas WHERE id = $1 AND activo = 1 LIMIT 1', [mesaId])).rows.length > 0;
    if (!ok) throw Object.assign(new Error('Mesa no encontrada.'), { status: 400 });
    const token = normText(body?.mesa_token || body?.t, 80);
    if (!firmaMesaValida(mesaId, token, secretMesa)) {
      throw Object.assign(new Error('QR de mesa inválido.'), { status: 403 });
    }
  } else if (origen === 'habitacion') {
    habitacionId = toInt(body?.habitacion_id);
    if (!habitacionId) throw Object.assign(new Error('Habitación inválida.'), { status: 400 });
    const ok = (await pool.query('SELECT id FROM habitaciones WHERE id = $1 AND activo = 1 LIMIT 1', [habitacionId])).rows.length > 0;
    if (!ok) throw Object.assign(new Error('Habitación no encontrada.'), { status: 400 });
  }

  const mapas = await cargarMapaPrecios(pool);
  const { items, total } = construirItemsPedido(body?.items, mapas);
  const tasa = await getTasa(pool);
  const totalBs = tasa ? Math.round(total * tasa * 100) / 100 : null;

  // El pago se habilita solo cuando el POS acepta el pedido: al crear no se
  // registra ninguna referencia ni se marca como reportado.
  const pagoEstado = 'pendiente';
  const pagoRef = null;

  const r = await pool.query(
    `INSERT INTO menu_pedidos_web
      (origen, mesa_id, habitacion_id, cliente_nombre, cliente_telefono, nota,
       items_json, total_usd, tasa_bcv, total_bs, metodo_pago, pago_estado, pago_ref, pago_detalle, estado)
     VALUES ($1,$2,$3,$4,$5,$6,$7::jsonb,$8,$9,$10,$11,$12,$13,$14::jsonb,'nuevo')
     RETURNING id, origen, mesa_id, habitacion_id, cliente_nombre, cliente_telefono, nota,
               estado, pago_estado, pago_ref, pago_detalle, metodo_pago, tasa_bcv, total_usd, total_bs, created_at`,
    [origen, mesaId, habitacionId, clienteNombre, clienteTelefono, nota,
     JSON.stringify(items), total, tasa, totalBs, metodoPago,
     pagoEstado, pagoRef, pagoDetalle]
  );
  const pedido = r.rows[0];

  // Notificación WhatsApp (best-effort)
  try {
    const destino = origen === 'mesa'
      ? `Mesa ${mesaId}`
      : origen === 'habitacion' ? `Habitación ${habitacionId}` : 'Pickup';
    const lineas = items.map((it) => {
      const cont = (it.contornos || []).map((c) => `${c.nombre}${c.cantidad > 1 ? ' x'+c.cantidad : ''}`).join(', ');
      return `- ${it.cantidad}x ${it.nombre}${cont ? ' ('+cont+')' : ''} $${(it.precio*it.cantidad).toFixed(2)}`;
    });
    const metodoTxt = pagoDetalle?.metodo_web === 'otros' ? 'Otros métodos de pago (WhatsApp)'
      : metodoPago === 'pago_movil' ? 'Pago Móvil'
        : metodoPago === 'binance' ? 'Binance Pay' : 'PV en caja';
    const msg = [
      `🛎️ *Nuevo pedido web #${pedido.id}*`,
      `Cliente: ${clienteNombre} (${clienteTelefono})`,
      `Origen: ${destino}`,
      `Pago: ${metodoTxt} (se habilita tras aceptar)`,
      'Confirmación: pendiente · Aceptar o rechazar en POS',
      '',
      ...lineas,
      '',
      `Total: $${Number(pedido.total_usd).toFixed(2)}${pedido.total_bs ? ' / Bs '+Number(pedido.total_bs).toFixed(2) : ''}`,
      nota ? `Nota: ${nota}` : null,
    ].filter(Boolean).join('\n');
    if (typeof notificar === 'function') await notificar(msg);
  } catch (_) { /* no romper creación */ }

  return {
    ok: true,
    pedido,
    pedido_id: pedido.id,
    estado: pedido.estado,
    pago_estado: pedido.pago_estado,
    total_usd: pedido.total_usd,
    total_bs: pedido.total_bs,
    tasa_bcv: tasa,
  };
}

async function getPedido(pool, id) {
  const r = await pool.query(
    `SELECT p.id, p.origen, p.mesa_id, p.habitacion_id, m.numero AS mesa_numero,
            h.numero AS habitacion_numero, p.cliente_nombre, p.cliente_telefono,
            p.nota, p.estado, p.pago_estado, p.pago_ref, p.pago_detalle,
            p.metodo_pago, p.tasa_bcv, p.total_usd, p.total_bs,
            p.created_at, p.updated_at, p.comanda_id
       FROM menu_pedidos_web p
       LEFT JOIN pos_mesas m ON m.id = p.mesa_id
       LEFT JOIN habitaciones h ON h.id = p.habitacion_id
      WHERE p.id = $1 LIMIT 1`,
    [id]
  );
  if (!r.rows.length) return null;
  return r.rows[0];
}

async function reportarPago(pool, id, body) {
  const ref = normText(body?.pago_ref || body?.referencia, 120);
  if (!ref) throw Object.assign(new Error('Referencia requerida.'), { status: 400 });
  const detalle = body?.pago_detalle && typeof body.pago_detalle === 'object' ? body.pago_detalle : { referencia: ref };
  const r = await pool.query(
    `UPDATE menu_pedidos_web
        SET pago_estado = 'reportado', pago_ref = $2,
            pago_detalle = COALESCE(pago_detalle, '{}'::jsonb) || $3::jsonb, updated_at = now()
      WHERE id = $1 AND estado = 'aceptado' AND pago_estado <> 'confirmado'
      RETURNING id, estado, pago_estado, pago_ref`,
    [id, ref, JSON.stringify(detalle)]
  );
  if (!r.rows.length) {
    const actual = await getPedido(pool, id);
    const msg = !actual ? 'Pedido no encontrado.'
      : actual.estado !== 'aceptado' ? 'El pedido aún no fue aceptado por el POS.'
        : 'El pago ya fue confirmado.';
    throw Object.assign(new Error(msg), { status: 409 });
  }
  return r.rows[0];
}

async function listarPedidos(pool, { estado, limit = 100 } = {}) {
  const lim = Math.max(1, Math.min(200, toInt(limit) || 100));
  let q = `SELECT p.*, m.numero AS mesa_numero, h.numero AS habitacion_numero
             FROM menu_pedidos_web p
             LEFT JOIN pos_mesas m ON m.id = p.mesa_id
             LEFT JOIN habitaciones h ON h.id = p.habitacion_id`;
  const params = [];
  if (estado) { params.push(String(estado)); q += ` WHERE p.estado = $${params.length}`; }
  q += ` ORDER BY p.created_at DESC LIMIT ${lim}`;
  const r = await pool.query(q, params);
  return r.rows;
}

async function adminActualizarPedido(pool, id, body, { esperadoEstado } = {}) {
  const estado = normText(body?.estado, 30).toLowerCase();
  const pagoEstado = normText(body?.pago_estado, 30).toLowerCase();
  const comandaId = toInt(body?.comanda_id);
  const campos = [];
  const params = [];
  const push = (sql, val) => { params.push(val); campos.push(`${sql} $${params.length}`); };
  if (['nuevo', 'aceptado', 'rechazado', 'cancelado'].includes(estado)) push('estado =', estado);
  if (['pendiente', 'reportado', 'confirmado', 'rechazado'].includes(pagoEstado)) push('pago_estado =', pagoEstado);
  if (comandaId !== null) push('comanda_id =', comandaId);
  if (campos.length === 0) throw Object.assign(new Error('Nada que actualizar.'), { status: 400 });
  let where = `WHERE id = $${params.length + 1}`;
  params.push(id);
  if (esperadoEstado) {
    where += ` AND estado = $${params.length + 1}`;
    params.push(esperadoEstado);
  }
  const r = await pool.query(
    `UPDATE menu_pedidos_web SET ${campos.join(', ')}, updated_at = now() ${where}
     RETURNING id, estado, pago_estado, comanda_id`,
    params
  );
  if (!r.rows.length) {
    throw Object.assign(
      new Error(esperadoEstado ? 'El pedido ya cambió de estado.' : 'Pedido no encontrado.'),
      { status: esperadoEstado ? 409 : 404 }
    );
  }
  return r.rows[0];
}

const MAX_IMAGEN_BYTES = 8 * 1024 * 1024;
const CARPETA_UPLOADS = path.join(__dirname, 'menu', 'uploads');

/// Guarda una imagen de plato recibida en base64 y devuelve la URL relativa
/// que se persiste en `platos.imagen_url`. La extensión se detecta por magic
/// bytes: no se confía en el nombre que envía el cliente.
function guardarImagenPlato(body) {
  const b64 = String(body?.imagen_base64 || '')
    .replace(/^data:image\/[a-zA-Z0-9.+-]+;base64,/, '')
    .replace(/\s+/g, '');
  if (!b64) throw Object.assign(new Error('Falta imagen_base64.'), { status: 400 });
  if (b64.length > Math.ceil(MAX_IMAGEN_BYTES * 4 / 3) + 16) {
    throw Object.assign(new Error('La imagen supera el límite de 8 MB.'), { status: 413 });
  }
  const buf = Buffer.from(b64, 'base64');
  if (buf.length === 0 || buf.length > MAX_IMAGEN_BYTES ||
      buf.toString('base64').replace(/=+$/, '') !== b64.replace(/=+$/, '')) {
    throw Object.assign(new Error('Imagen base64 inválida.'), { status: 400 });
  }
  let ext = null;
  if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) ext = 'jpg';
  else if (buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47) ext = 'png';
  else if (buf.subarray(0, 4).toString('ascii') === 'RIFF' && buf.subarray(8, 12).toString('ascii') === 'WEBP') ext = 'webp';
  else if (buf.subarray(0, 3).toString('ascii') === 'GIF') ext = 'gif';
  if (!ext) throw Object.assign(new Error('Formato de imagen no soportado (use JPG, PNG, WEBP o GIF).'), { status: 400 });

  fs.mkdirSync(CARPETA_UPLOADS, { recursive: true });
  const nombre = `plato_${Date.now()}_${crypto.randomBytes(6).toString('hex')}.${ext}`;
  fs.writeFileSync(path.join(CARPETA_UPLOADS, nombre), buf);
  return `/menu/uploads/${nombre}`;
}

function crearRouter({ pool, notificar, authToken }) {
  const express = require('express');
  const router = express.Router();
  const secretMesa = process.env.MENU_MESA_SECRET || authToken || 'menu-secret';

  // --- Público ---
  router.get('/api/config', async (req, res) => {
    try { res.json(await getConfig(pool)); }
    catch (e) { res.status(500).json({ ok: false, error: e.message }); }
  });

  router.get('/api/catalogo', async (req, res) => {
    try { res.json(await getCatalogo(pool)); }
    catch (e) { res.status(500).json({ ok: false, error: e.message }); }
  });

  router.get('/api/mesas', async (req, res) => {
    try { res.json(await getMesas(pool)); }
    catch (e) { res.status(500).json({ ok: false, error: e.message }); }
  });

  router.get('/api/habitaciones', async (req, res) => {
    try { res.json(await getHabitaciones(pool)); }
    catch (e) { res.status(500).json({ ok: false, error: e.message }); }
  });

  // rate limit simple en memoria
  const hits = new Map();
  function rateLimit(req, res, next) {
    const ip = req.headers['x-forwarded-for']?.split(',')[0]?.trim() || req.socket?.remoteAddress || 'ip';
    const now = Date.now();
    const slot = Math.floor(now / 60000);
    const k = `${ip}:${slot}`;
    const n = (hits.get(k) || 0) + 1;
    hits.set(k, n);
    if (hits.size > 5000) { for (const [key] of hits) { if (!key.endsWith(':'+slot)) hits.delete(key); } }
    if (n > 30) return res.status(429).json({ ok: false, error: 'Demasiadas solicitudes, intenta en un momento.' });
    next();
  }

  router.post('/api/pedidos', rateLimit, async (req, res) => {
    try {
      const out = await crearPedido(pool, req.body || {}, { notificar, secretMesa });
      res.status(201).json(out);
    } catch (e) {
      res.status(e.status || 500).json({ ok: false, error: e.message || 'Error creando pedido.' });
    }
  });

  router.get('/api/pedidos/:id', async (req, res) => {
    try {
      const id = toInt(req.params.id);
      const p = id ? await getPedido(pool, id) : null;
      if (!p) return res.status(404).json({ ok: false, error: 'Pedido no encontrado.' });
      res.json({ ok: true, pedido: p });
    } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
  });

  router.post('/api/pedidos/:id/pago', rateLimit, async (req, res) => {
    try {
      const id = toInt(req.params.id);
      if (!id) return res.status(400).json({ ok: false, error: 'Id inválido.' });
      const p = await reportarPago(pool, id, req.body || {});
      res.json({ ok: true, pedido: p });
    } catch (e) { res.status(e.status || 500).json({ ok: false, error: e.message }); }
  });

  // --- Admin (protegido por x-auth-token en server.js / middleware externo) ---
  router.post('/api/admin/imagen', (req, res) => {
    try {
      const url = guardarImagenPlato(req.body || {});
      res.status(201).json({ ok: true, url });
    } catch (e) {
      res.status(e.status || 500).json({ ok: false, error: e.message });
    }
  });

  router.get('/api/admin/pedidos', async (req, res) => {
    try {
      const estado = normText(req.query.estado, 30) || null;
      const pedidos = await listarPedidos(pool, { estado: estado || undefined, limit: req.query.limit });
      res.json({ ok: true, pedidos });
    } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
  });

  router.post('/api/admin/pedidos/:id/estado', async (req, res) => {
    try {
      const id = toInt(req.params.id);
      if (!id) return res.status(400).json({ ok: false, error: 'Id inválido.' });
      const pedido = await adminActualizarPedido(pool, id, req.body || {});
      res.json({ ok: true, pedido });
    } catch (e) { res.status(e.status || 500).json({ ok: false, error: e.message }); }
  });

  // confirmar pago
  router.post('/api/admin/pedidos/:id/confirmar-pago', async (req, res) => {
    try {
      const id = toInt(req.params.id);
      if (!id) return res.status(400).json({ ok: false, error: 'Id inválido.' });
      const pedido = await adminActualizarPedido(
        pool, id, { pago_estado: 'confirmado' }, { esperadoEstado: 'aceptado' }
      );
      res.json({ ok: true, pedido });
    } catch (e) { res.status(e.status || 500).json({ ok: false, error: e.message }); }
  });

  // rechazar
  router.post('/api/admin/pedidos/:id/rechazar', async (req, res) => {
    try {
      const id = toInt(req.params.id);
      if (!id) return res.status(400).json({ ok: false, error: 'Id inválido.' });
      const pedido = await adminActualizarPedido(pool, id, { estado: 'rechazado' }, { esperadoEstado: 'nuevo' });
      res.json({ ok: true, pedido });
    } catch (e) { res.status(e.status || 500).json({ ok: false, error: e.message }); }
  });

  // aceptar (POS envía comanda_id después de crearla en el turno actual)
  router.post('/api/admin/pedidos/:id/aceptar', async (req, res) => {
    try {
      const id = toInt(req.params.id);
      if (!id) return res.status(400).json({ ok: false, error: 'Id inválido.' });
      const comandaId = toInt(req.body?.comanda_id);
      const pedido = await adminActualizarPedido(pool, id, {
        estado: 'aceptado',
        ...(comandaId !== null ? { comanda_id: comandaId } : {}),
      }, { esperadoEstado: 'nuevo' });
      res.json({ ok: true, pedido });
    } catch (e) { res.status(e.status || 500).json({ ok: false, error: e.message }); }
  });

  // link firmado para QR de mesa
  router.get('/api/admin/mesa-link/:id', async (req, res) => {
    const id = toInt(req.params.id);
    if (!id) return res.status(400).json({ ok: false, error: 'Id inválido.' });
    const token = hmacMesa(id, secretMesa);
    res.json({ ok: true, mesa_id: id, token, path: `/menu?tipo=mesa&id=${id}&t=${token}` });
  });

  router.get('/api/admin/habitacion-link', async (_req, res) => {
    res.json({ ok: true, path: '/menu?tipo=habitacion' });
  });

  return { router, secretMesa, hmacMesa };
}

module.exports = { crearRouter, hmacMesa, firmaMesaValida, normalizarCuentasPagoMovil };
