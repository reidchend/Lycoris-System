(() => {
  const $ = (id) => document.getElementById(id);
  const fmtUsd = (n) => '$' + (Number(n)||0).toFixed(2);
  const fmtBs = (n) => 'Bs ' + (Number(n)||0).toLocaleString('es-VE', {minimumFractionDigits:2, maximumFractionDigits:2});

  const params = new URLSearchParams(location.search);
  const origen = (params.get('tipo') || params.get('origen') || (params.get('m') ? 'mesa' : 'pickup')).toLowerCase();
  const mesaId = params.get('id') || params.get('m') || params.get('mesa') || '';
  const mesaToken = params.get('t') || params.get('token') || '';

  const S = {
    config: null, catalogo: null, mesas: [], habitaciones: [],
    catId: 'all', catKind: 'all', subId: null, cart: [], metodo: 'pv_caja', pagoMovilIdx: 0,
    pedidoId: null, poll: null,
  };

  const BASE = (() => {
    const p = location.pathname;
    // /menu, /menu/, /menu/index.html
    if (p.endsWith('/')) return p.slice(0, -1);
    if (p.endsWith('/index.html')) return p.slice(0, -'/index.html'.length);
    // /menu (no trailing slash) -> treat as /menu
    return p;
  })();

  function api(path, opts) {
    const url = path.startsWith('http') ? path : (BASE + path.replace(/^\./, ''));
    return fetch(url, { headers: { 'Content-Type': 'application/json' }, ...opts })
      .then(async (r) => {
        const d = await r.json().catch(() => ({}));
        if (!r.ok || d.ok === false) throw new Error(d.error || ('Error ' + r.status));
        return d;
      });
  }

  function show(view) {
    ['viewCatalog','viewCart','viewCheckout','viewOk'].forEach(v => $(v).classList.toggle('hidden', v !== view));
    $('bar').classList.toggle('hidden', view !== 'viewCatalog');
    $('backLink').classList.toggle('hidden', view === 'viewCatalog');
  }
  window.showCatalog = () => show('viewCatalog');
  window.showCart = () => { renderCart(); show('viewCart'); };
  window.showCheckout = () => { if (!S.cart.length) return; renderCheckout(); show('viewCheckout'); };

  function cartTotal() { return S.cart.reduce((s, i) => s + i.precio * i.cantidad, 0); }
  function cartCount() { return S.cart.reduce((s, i) => s + i.cantidad, 0); }
  function syncBar() {
    $('barTotal').textContent = fmtUsd(cartTotal());
    $('barCount').textContent = cartCount() + (cartCount() === 1 ? ' producto' : ' productos');
  }

  function subPadrePosId(sub) {
    return sub.pos_categoria_padre_id || sub.categoria_padre_id || null;
  }

  function catsDisponibles() {
    const c = S.catalogo; if (!c) return [];
    // Categorías POS visibles + categorías de platos raíz (sin padre)
    const pos = c.categorias.map(x => ({...x, _kind:'pos'}));
    const platosRaiz = c.subcategorias
      .filter(s => !s.plato_categoria_padre_id && !subPadrePosId(s))
      .map(s => ({ id: 'sc:'+s.id, _subId: s.id, nombre: s.nombre, color: s.color, _kind:'plato_raiz' }));
    return [...pos, ...platosRaiz];
  }

  function subsDeCategoriaPos(catPosId) {
    const c = S.catalogo; if (!c) return [];
    // subcategorías raíz de esta categoría POS
    return c.subcategorias.filter(s => !s.plato_categoria_padre_id && subPadrePosId(s) === catPosId);
  }

  function subsHijas(subId) {
    const c = S.catalogo; if (!c) return [];
    return c.subcategorias.filter(s => s.plato_categoria_padre_id === subId);
  }

  function platosDeSubArbol(subId) {
    const c = S.catalogo; if (!c) return [];
    return platosDeSubArbolFiltrado(subId, c.platos);
  }

  function platosDeSubArbolFiltrado(subId, platos) {
    const c = S.catalogo; if (!c) return [];
    const ids = new Set([subId]);
    const stack = [subId];
    while (stack.length) {
      const cur = stack.pop();
      subsHijas(cur).forEach(ch => { if (!ids.has(ch.id)) { ids.add(ch.id); stack.push(ch.id); } });
    }
    return platos.filter(p => ids.has(p.categoria_id));
  }

  function platosMenu() {
    const c = S.catalogo; if (!c) return [];
    // excluir contornos del listado principal (se eligen dentro del plato)
    return c.platos.filter(p => !p.es_contorno);
  }

  function itemsDeVista() {
    const c = S.catalogo; if (!c) return [];
    const platos = platosMenu();
    if (S.catId === 'all') return [...c.productos, ...platos];
    const subs = subsDeCategoriaPos(S.catId);
    if (S.subId) return platosDeSubArbolFiltrado(S.subId, platos);
    // categoría POS seleccionada, sin sub seleccionada: mostrar productos directos + platos de todos sus subs
    const prods = c.productos.filter(p => p.categoria_id === S.catId);
    const subIdsRaiz = subs.map(s => s.id);
    let platosOut = [];
    if (subIdsRaiz.length) {
      const all = new Set();
      subIdsRaiz.forEach(id => platosDeSubArbolFiltrado(id, platos).forEach(p => all.add(p.id)));
      platosOut = platos.filter(p => all.has(p.id));
    } else {
      platosOut = platos.filter(p => p.categoria_id === S.catId);
    }
    return [...prods, ...platosOut];
  }

  function renderCats() {
    const el = $('cats');
    const cats = catsDisponibles();
    const all = [{id:'all', nombre:'Todo', _kind:'all'}, ...cats];
    el.innerHTML = all.map(c => {
      const active = S.catId === c.id;
      return `<button class="cat ${active?'active':''}" data-id="${esc(String(c.id))}" data-kind="${c._kind||'pos'}">${esc(c.nombre)}</button>`;
    }).join('');
    el.querySelectorAll('.cat').forEach(b => b.addEventListener('click', () => {
      const kind = b.dataset.kind;
      const raw = b.dataset.id;
      if (raw === 'all') { S.catId = 'all'; S.subId = null; S.catKind = 'all'; }
      else if (kind === 'plato_raiz') { S.catId = raw; S.subId = Number(raw.replace('sc:','')); S.catKind = 'plato_raiz'; }
      else { S.catId = Number(raw); S.subId = null; S.catKind = 'pos'; }
      renderCats(); renderSubCats(); renderGrid();
    }));
    renderSubCats();
  }

  function renderSubCats() {
    let el = document.getElementById('subcats');
    if (!el) {
      el = document.createElement('div');
      el.id = 'subcats';
      el.className = 'cats';
      const cats = $('cats');
      cats.parentNode.insertBefore(el, cats.nextSibling);
    }
    if (S.catId === 'all') { el.innerHTML = ''; el.classList.add('hidden'); return; }

    // modo categoría de platos raíz (sin padre POS)
    if (S.catKind === 'plato_raiz') {
      const raizId = Number(String(S.catId).replace('sc:',''));
      const nivel1 = subsHijas(raizId);
      if (!nivel1.length) { el.innerHTML = ''; el.classList.add('hidden'); return; }
      let nivel = nivel1;
      let parentId = raizId; // "Todos" significa todo el árbol de la raíz
      if (S.subId && S.subId !== raizId) {
        const hijos = subsHijas(S.subId);
        if (hijos.length) { nivel = hijos; parentId = S.subId; }
        else {
          const c = S.catalogo;
          const sel = c.subcategorias.find(s => s.id === S.subId);
          if (sel && sel.plato_categoria_padre_id) {
            nivel = subsHijas(sel.plato_categoria_padre_id);
            parentId = sel.plato_categoria_padre_id;
          }
        }
      }
      el.classList.remove('hidden');
      const canBack = (S.subId && S.subId !== raizId);
      const back = canBack ? `<button class="cat" data-sid="__back__" style="font-size:12px;padding:6px 12px">←</button>` : '';
      const todosVal = String(parentId);
      const chips = [{id: todosVal, nombre:'Todos', _isTodos:true}, ...nivel.map(s=>({id:String(s.id), nombre:s.nombre, _isTodos:false}))];
      el.innerHTML = back + chips.map(s => {
        const active = s._isTodos ? (S.subId === parentId) : (S.subId === Number(s.id));
        return `<button class="cat ${active?'active':''}" data-sid="${esc(s.id)}" style="font-size:12px;padding:6px 12px">${esc(s.nombre)}</button>`;
      }).join('');
      el.querySelectorAll('[data-sid]').forEach(b => b.addEventListener('click', () => {
        const v = b.dataset.sid;
        if (v === '__back__') {
          const c = S.catalogo;
          const cur = c.subcategorias.find(s => s.id === S.subId);
          const up = cur && cur.plato_categoria_padre_id ? cur.plato_categoria_padre_id : raizId;
          S.subId = up;
        } else {
          S.subId = Number(v);
        }
        renderSubCats(); renderGrid();
      }));
      return;
    }

    // modo categoría POS (con subcategorías ligadas)
    const raiz = subsDeCategoriaPos(S.catId);
    if (!raiz.length) { el.innerHTML = ''; el.classList.add('hidden'); return; }
    let nivel = raiz;
    let parentId = null;
    if (S.subId) {
      const hijos = subsHijas(S.subId);
      if (hijos.length) { nivel = hijos; parentId = S.subId; }
      else {
        const c = S.catalogo;
        const sel = c.subcategorias.find(s => s.id === S.subId);
        if (sel && sel.plato_categoria_padre_id) {
          nivel = subsHijas(sel.plato_categoria_padre_id);
          parentId = sel.plato_categoria_padre_id;
        } else {
          nivel = raiz; parentId = null;
        }
      }
    }
    el.classList.remove('hidden');
    const back = parentId ? `<button class="cat" data-sid="__back__" style="font-size:12px;padding:6px 12px">←</button>` : '';
    const todosLabel = parentId ? 'Todos aquí' : 'Todos';
    const todosVal = parentId ? String(parentId) : '';
    const all = [{id: todosVal, nombre: todosLabel, _isTodos:true}, ...nivel.map(s=>({id:String(s.id), nombre:s.nombre, _isTodos:false}))];
    el.innerHTML = back + all.map(s => {
      const active = s._isTodos ? (S.subId === (parentId ?? null)) : (S.subId === Number(s.id));
      return `<button class="cat ${active?'active':''}" data-sid="${esc(s.id)}" style="font-size:12px;padding:6px 12px">${esc(s.nombre)}</button>`;
    }).join('');
    el.querySelectorAll('[data-sid]').forEach(b => b.addEventListener('click', () => {
      const v = b.dataset.sid;
      if (v === '__back__') {
        const c = S.catalogo;
        const cur = c.subcategorias.find(s => s.id === S.subId);
        S.subId = (cur && cur.plato_categoria_padre_id) ? cur.plato_categoria_padre_id : null;
      } else {
        S.subId = v === '' ? null : Number(v);
      }
      renderSubCats(); renderGrid();
    }));
  }

  function esc(s){ return String(s??'').replace(/[&<>"]/g, m=>({ '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;' }[m])); }

  function renderGrid() {
    const items = itemsDeVista();
    $('emptyCat').classList.toggle('hidden', items.length !== 0);
    $('grid').innerHTML = items.map(it => `
      <div class="card">
        <div class="name">${esc(it.nombre)}</div>
        ${it.descripcion ? `<div class="desc">${esc(it.descripcion)}</div>` : ''}
        <div class="meta">${it.tipo==='plato' ? (it.lleva_contornos ? 'Plato · elige contornos' : 'Plato') : (it.unidad_medida || 'Producto')}</div>
        <div class="price">${fmtUsd(it.precio)}</div>
        <button class="btn btn-soft" data-add="${it.tipo}:${it.id}">Agregar</button>
      </div>`).join('');
    $('grid').querySelectorAll('[data-add]').forEach(b => b.addEventListener('click', () => {
      const [tipo, id] = b.dataset.add.split(':');
      onAddClick(tipo, Number(id));
    }));
  }

  function findItem(tipo, id) {
    const c = S.catalogo;
    return (tipo === 'producto' ? c.productos : c.platos).find(x => x.id === id);
  }

  function contornosDePlato(platoId) {
    const c = S.catalogo;
    const rels = c.contornos_rel.filter(r => r.plato_id === platoId);
    return rels.map(r => {
      const info = c.contornos.find(x => x.id === r.contorno_id) || c.platos.find(x => x.id === r.contorno_id);
      return info ? { ...info, max_seleccionar: r.max_seleccionar } : null;
    }).filter(Boolean);
  }

  window.closeModal = () => $('modal').classList.add('hidden');

  function onAddClick(tipo, id) {
    const it = findItem(tipo, id);
    if (!it) return;
    if (tipo === 'plato' && it.lleva_contornos) {
      const conts = contornosDePlato(id);
      if (conts.length) { openContornosModal(it, conts); return; }
    }
    addToCart({ ...it, tipo, contornos: [] });
  }

  function openContornosModal(plato, conts) {
    $('mTitle').textContent = plato.nombre;
    $('mDesc').textContent = 'Selecciona tus contornos.';
    $('mPrice').textContent = fmtUsd(plato.precio);
    const maxTotal = conts.reduce((s,c)=>s+Math.max(1,c.max_seleccionar||1),0);
    $('mBody').innerHTML = `<div class="muted" style="margin-bottom:8px">Puedes elegir hasta ${maxTotal} en total.</div>` +
      conts.map(c => `
        <label class="row" style="padding:8px 0;border-bottom:1px solid var(--line)">
          <span style="flex:1">${esc(c.nombre)}</span>
          <input type="number" min="0" max="${Math.max(1,c.max_seleccionar||1)}" value="0" data-cid="${c.id}" style="width:80px;flex:0 0 80px">
        </label>`).join('');
    $('mAdd').onclick = () => {
      let usados = 0; const elegidos = [];
      $('mBody').querySelectorAll('[data-cid]').forEach(inp => {
        const q = Math.max(0, Math.min(Number(inp.max)||1, Number(inp.value)||0));
        if (q <= 0) return;
        const take = Math.max(0, Math.min(q, maxTotal - usados));
        if (take <= 0) return;
        const c = conts.find(x => x.id === Number(inp.dataset.cid));
        elegidos.push({ id: c.id, nombre: c.nombre, cantidad: take });
        usados += take;
      });
      if (!elegidos.length) { alert('Selecciona al menos un contorno.'); return; }
      addToCart({ ...plato, tipo:'plato', contornos: elegidos });
      closeModal();
    };
    $('modal').classList.remove('hidden');
  }

  function keyOf(it) { return it.tipo+':'+it.id+':'+JSON.stringify((it.contornos||[]).map(c=>[c.id,c.cantidad])); }

  function addToCart(it) {
    const k = keyOf(it);
    const ex = S.cart.find(x => x._k === k);
    if (ex) ex.cantidad += 1; else S.cart.push({ _k:k, tipo:it.tipo, id:it.id, nombre:it.nombre, precio:Number(it.precio)||0, cantidad:1, contornos: it.contornos||[] });
    syncBar(); renderCart();
  }

  function changeQty(k, delta) {
    const it = S.cart.find(x => x._k === k); if (!it) return;
    it.cantidad += delta;
    if (it.cantidad <= 0) S.cart = S.cart.filter(x => x._k !== k);
    syncBar(); renderCart();
  }
  window.changeQty = changeQty;

  function renderCart() {
    const el = $('cartList');
    $('cartEmpty').classList.toggle('hidden', S.cart.length !== 0);
    el.innerHTML = S.cart.map(it => {
      const cont = (it.contornos||[]).map(c=>`${esc(c.nombre)}${c.cantidad>1?' x'+c.cantidad:''}`).join(', ');
      return `<div class="cart-item">
        <div style="flex:1">
          <div class="name">${esc(it.nombre)}</div>
          ${cont?`<div class="meta">Contornos: ${cont}</div>`:''}
          <div class="meta">${fmtUsd(it.precio)} c/u</div>
        </div>
        <div class="qty">
          <button class="qbtn" onclick="changeQty('${it._k}',-1)">−</button>
          <strong>${it.cantidad}</strong>
          <button class="qbtn" onclick="changeQty('${it._k}',1)">+</button>
        </div>
        <div style="width:84px;text-align:right;font-weight:700">${fmtUsd(it.precio*it.cantidad)}</div>
      </div>`;
    }).join('');
    const total = cartTotal(); const tasa = S.config?.tasa_bcv;
    $('cartTotals').innerHTML = `<div class="box">Total: ${fmtUsd(total)}</div>` + (tasa?`<div class="box">${fmtBs(total*tasa)}</div>`:'');
    $('btnToCheckout').disabled = S.cart.length === 0;
  }

  function renderCheckout() {
    // origen
    const info = $('origenInfo');
    if (origen === 'mesa') {
      info.innerHTML = `<span class="chip">Mesa ${esc(mesaId || '?')}</span> <span class="muted">Tu pedido se enviará a esta mesa.</span>`;
      $('habWrap').classList.add('hidden');
    } else if (origen === 'habitacion') {
      info.innerHTML = `<span class="chip">Habitación</span> <span class="muted">Selecciona tu habitación.</span>`;
      $('habWrap').classList.remove('hidden');
      const sel = $('fHabitacion');
      sel.innerHTML = '<option value="">Selecciona una habitación</option>' +
        S.habitaciones.map(h => `<option value="${h.id}">Hab. ${esc(h.numero)}${h.tipo?(' · '+esc(h.tipo)):''}</option>`).join('');
    } else {
      info.innerHTML = `<span class="chip">Pedido</span> <span class="muted">Para retirar / consumo.</span>`;
      $('habWrap').classList.add('hidden');
    }
    renderPayMethods();
  }

  function renderPayMethods() {
    const cfg = S.config || {}; const m = cfg.metodos_pago || {};
    const total = cartTotal(); const tasa = cfg.tasa_bcv;
    const methods = [
      { id:'pago_movil', label:'Pago Móvil', enabled: !!m.pago_movil?.habilitado, sub: m.pago_movil?.habilitado ? 'Transfiere y reporta la referencia.' : 'No disponible.' },
      { id:'binance', label:'Binance Pay', enabled: false, sub: 'Pendiente de implementación.' },
      { id:'pv_caja', label:'Pago en caja / Punto', enabled: true, sub: 'Pagas al recibir o en caja.' },
    ];
    if (!methods.find(x=>x.id===S.metodo && x.enabled)) S.metodo = methods.find(x=>x.enabled)?.id || 'pv_caja';
    $('payMethods').innerHTML = methods.map(x => `
      <div class="pm ${S.metodo===x.id?'sel':''} ${!x.enabled?'hidden':''}" data-pm="${x.id}">
        <div class="pm-title">${esc(x.label)} ${x.id==='binance'?'<span class="badge">Próximamente</span>':''}</div>
        <small>${esc(x.sub)}</small>
      </div>`).join('');
    $('payMethods').querySelectorAll('[data-pm]').forEach(el => el.addEventListener('click', () => {
      S.metodo = el.dataset.pm; renderPayMethods();
    }));
    renderPmDetalle(total, tasa, m);
  }

  function renderPmDetalle(total, tasa, m) {
    const el = $('pmDetalle');
    if (S.metodo === 'pago_movil') {
      const cuentas = m.pago_movil?.cuentas || [];
      el.innerHTML = `
        <div class="panel" style="padding:12px">
          <h3>Datos Pago Móvil</h3>
          ${cuentas.length ? cuentas.map((c,i)=>`
            <label class="row" style="align-items:flex-start;gap:10px;padding:8px 0;border-bottom:1px solid var(--line)">
              <input type="radio" name="pmc" style="width:auto;flex:0" ${S.pagoMovilIdx===i?'checked':''} data-pmi="${i}">
              <div>
                <div style="font-weight:700">${esc(c.banco||'Banco')}</div>
                <div class="muted">${c.telefono?`Tel: ${esc(c.telefono)} · `:''}${c.cedula?`CI/RIF: ${esc(c.cedula)}`:''}</div>
                ${c.titular?`<div class="muted">Titular: ${esc(c.titular)}</div>`:''}
              </div>
            </label>`).join('') : '<div class="muted">No hay cuentas configuradas. Selecciona otro método.</div>'}
          <div class="kpi"><div class="box">${fmtUsd(total)}</div>${tasa?`<div class="box">${fmtBs(total*tasa)}</div><div class="box">Tasa: ${Number(tasa).toFixed(2)}</div>`:`<div class="box">Tasa no configurada</div>`}</div>
          <label>Referencia / últimos dígitos (opcional, puedes reportarla luego)</label>
          <input id="fRef" placeholder="Ej: 123456" maxlength="120" />
        </div>`;
      el.querySelectorAll('[data-pmi]').forEach(r => r.addEventListener('change', () => { S.pagoMovilIdx = Number(r.dataset.pmi); }));
    } else if (S.metodo === 'binance') {
      el.innerHTML = `<div class="panel"><span class="badge">Próximamente</span> <span class="muted">Binance Pay estará disponible pronto. Por ahora usa Pago Móvil o pago en caja.</span></div>`;
    } else {
      el.innerHTML = `<div class="muted">Pagarás al retirar / en caja (punto o efectivo).</div>`;
    }
  }

  async function enviarPedido() {
    $('checkoutErr').textContent = '';
    const nombre = $('fNombre').value.trim();
    const telefono = $('fTelefono').value.trim();
    const nota = $('fNota').value.trim();
    if (!nombre) return $('checkoutErr').textContent = 'El nombre es obligatorio.';
    if (!telefono) return $('checkoutErr').textContent = 'El teléfono es obligatorio.';
    if (origen === 'mesa' && !mesaId) return $('checkoutErr').textContent = 'Falta la mesa del QR.';
    let habitacion_id = null;
    if (origen === 'habitacion') {
      habitacion_id = Number($('fHabitacion').value);
      if (!habitacion_id) return $('checkoutErr').textContent = 'Selecciona una habitación.';
    }
    if (S.metodo === 'binance') return $('checkoutErr').textContent = 'Binance Pay aún no está disponible.';
    if (S.metodo === 'pago_movil') {
      const cuentas = S.config?.metodos_pago?.pago_movil?.cuentas || [];
      if (!cuentas.length) return $('checkoutErr').textContent = 'No hay cuentas de Pago Móvil configuradas.';
    }
    const ref = $('fRef') ? $('fRef').value.trim() : '';
    const cuentas = S.config?.metodos_pago?.pago_movil?.cuentas || [];
    const pago_detalle = S.metodo === 'pago_movil' ? { cuenta: cuentas[S.pagoMovilIdx] || null, referencia: ref || null } : null;

    const body = {
      origen: origen === 'mesa' ? 'mesa' : origen === 'habitacion' ? 'habitacion' : 'pickup',
      mesa_id: origen === 'mesa' ? Number(mesaId) : null,
      mesa_token: origen === 'mesa' ? mesaToken : null,
      habitacion_id,
      cliente_nombre: nombre,
      cliente_telefono: telefono,
      nota: nota || null,
      metodo_pago: S.metodo,
      pago_ref: ref || null,
      pago_detalle,
      items: S.cart.map(it => ({
        tipo: it.tipo, id: it.id, cantidad: it.cantidad,
        contornos: (it.contornos||[]).map(c => ({ id: c.id, cantidad: c.cantidad })),
      })),
    };

    const btn = $('btnEnviar'); btn.disabled = true; btn.textContent = 'Enviando...';
    try {
      const r = await api('./api/pedidos', { method:'POST', body: JSON.stringify(body) });
      S.pedidoId = r.pedido?.id;
      showOk(r.pedido);
      S.cart = []; syncBar(); renderCart();
    } catch (e) {
      $('checkoutErr').textContent = e.message || 'No se pudo enviar el pedido.';
    } finally {
      btn.disabled = false; btn.textContent = 'Enviar pedido';
    }
  }
  window.enviarPedido = enviarPedido;

  function showOk(pedido) {
    $('okMsg').textContent = `Pedido #${pedido?.id || ''} enviado. ${S.metodo==='pago_movil' ? 'Tu pago quedará como reportado/pendiente hasta confirmación.' : S.metodo==='pv_caja' ? 'Pagarás en caja/al recibir.' : ''}`;
    const total = cartTotalBeforeClear();
    $('okKpi').innerHTML = `<div class="box">#${pedido?.id||'-'}</div><div class="box">${fmtUsd(pedido?.total_usd ?? total)}</div>` + (pedido?.total_bs?`<div class="box">${fmtBs(pedido.total_bs)}</div>`:'');
    $('okEstado').textContent = 'Estado: recibido. La cocina/recepción lo confirmará.';
    show('viewOk');
    startPolling(pedido?.id);
  }

  let lastTotal = 0;
  function cartTotalBeforeClear(){ return cartTotal() || lastTotal; }
  const _addToCartOrig = addToCart;
  // track last total
  const _sync = syncBar; syncBar = function(){ lastTotal = cartTotal() || lastTotal; _sync(); };

  function startPolling(id) {
    if (S.poll) clearInterval(S.poll);
    if (!id) return;
    S.poll = setInterval(async () => {
      try {
        const r = await api(`./api/pedidos/${id}`);
        const p = r.pedido;
        if (!p) return;
        const est = p.estado === 'aceptado' ? 'aceptado ✅' : p.estado === 'rechazado' ? 'rechazado' : p.estado === 'cancelado' ? 'cancelado' : 'recibido (en revisión)';
        const pago = p.pago_estado === 'confirmado' ? 'pago confirmado' : p.pago_estado === 'reportado' ? 'pago reportado' : 'pago pendiente';
        $('okEstado').textContent = `Estado: ${est} · ${pago}.`;
        if (['aceptado','rechazado','cancelado'].includes(p.estado)) { clearInterval(S.poll); S.poll = null; }
      } catch (_) {}
    }, 6000);
  }

  function resetAll() {
    if (S.poll) { clearInterval(S.poll); S.poll = null; }
    S.cart = []; S.pedidoId = null; lastTotal = 0;
    $('fNombre').value = ''; $('fTelefono').value = ''; $('fNota').value='';
    syncBar(); renderCart(); show('viewCatalog');
  }
  window.resetAll = resetAll;

  async function init() {
    try {
      const [cfg, cat] = await Promise.all([api('./api/config'), api('./api/catalogo')]);
      S.config = cfg; S.catalogo = cat;
      $('brand').textContent = cfg.nombre_negocio ? `Menú · ${cfg.nombre_negocio}` : 'Menú';
      // habitaciones si aplica
      if (origen === 'habitacion') {
        try { const h = await api('./api/habitaciones'); S.habitaciones = h.habitaciones || []; } catch (_) { S.habitaciones = []; }
      }
      if (origen === 'mesa' && mesaId) {
        $('sub').textContent = `Mesa ${mesaId} · Elige y envía tu pedido`;
      } else if (origen === 'habitacion') {
        $('sub').textContent = 'Selecciona tu habitación y envía tu pedido';
      }
      // preseleccionar metodo disponible
      const m = cfg.metodos_pago || {};
      if (m.pago_movil?.habilitado) S.metodo = 'pago_movil'; else S.metodo = 'pv_caja';
      renderCats(); renderGrid(); syncBar();
    } catch (e) {
      $('grid').innerHTML = `<div class="empty">No se pudo cargar el menú. ${esc(e.message)}<br><small>Verifica la conexión.</small></div>`;
      console.error(e);
    }
  }

  init();
})();
