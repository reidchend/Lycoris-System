(() => {
  const $ = (id) => document.getElementById(id);
  const fmtUsd = (n) => '$' + (Number(n)||0).toFixed(2);
  const fmtBs = (n) => 'Bs ' + (Number(n)||0).toLocaleString('es-VE', {minimumFractionDigits:2, maximumFractionDigits:2});
  const esc = (s) => String(s??'').replace(/[&<>"]/g, m=>({ '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;' }[m]));

  function countSubArbol(subId) { return platosDeSubArbolFiltrado(subId, platosMenu()).length; }

  function openNavSheet() {
    const c = S.catalogo; if (!c) return;
    const groups = catsDisponibles().map(cat => {
      if (cat._kind === 'plato_raiz') {
        const raizId = cat._subId;
        const subs = subsHijas(raizId);
        const total = countSubArbol(raizId) + c.productos.filter(p => p.categoria_id === raizId).length;
        return { label: cat.nombre, total, id: String(cat.id), kind: 'plato_raiz',
          subs: subs.map(sc => ({ id: sc.id, label: sc.nombre, count: countSubArbol(sc.id) })) };
      }
      const prods = c.productos.filter(p => p.categoria_id === cat.id).length;
      const subs = subsDeCategoriaPos(cat.id);
      let total = prods;
      const subList = subs.map(sc => {
        const n = countSubArbol(sc.id) + c.productos.filter(p => p.categoria_id === sc.id).length;
        total += n;
        return { id: sc.id, label: sc.nombre, count: n };
      });
      if (!subs.length) total += platosMenu().filter(p => p.categoria_id === cat.id).length;
      return { label: cat.nombre, total, id: String(cat.id), kind: 'pos', subs: subList };
    });

    let html = `<div class="nav-group"><h4>Todo</h4><div class="nav-chips">
      <button class="nav-chip ${S.catId==='all'?'active':''}" data-nav-id="all">Todo el menú</button></div></div>`;
    html += groups.map(g => `
      <div class="nav-group">
        <h4>${esc(g.label)}${g.total?` · ${g.total}`:''}</h4>
        <div class="nav-chips">
          <button class="nav-chip ${S.catId===g.id?'active':''}" data-nav-id="${esc(g.id)}" data-nav-kind="${g.kind}">Ver ${esc(g.label)}</button>
          ${g.subs.map(sc => `<button class="nav-chip ${S.subId===sc.id?'active':''}" data-nav-id="${esc(g.id)}" data-nav-kind="${g.kind}" data-nav-sub="${sc.id}">${esc(sc.label)}${sc.count?`<span class="cnt">${sc.count}</span>`:''}</button>`).join('')}
        </div>
      </div>`).join('');
    $('navGroups').innerHTML = html;
    $('navGroups').querySelectorAll('[data-nav-id]').forEach(b => b.addEventListener('click', () => {
      const id = b.dataset.navId;
      S.search = '';
      $('searchInput').value = '';
      S.vistaInicial = true;
      S.busquedaDesdeInicio = false;
      if (id === 'all') {
        S.abiertas.clear();
      } else {
        S.abiertas.add(id);
        if (b.dataset.navSub) {
          const subKey = 'sub:' + b.dataset.navSub;
          S.abiertas.add(subKey);
          S.abiertas.add(id);
        }
      }
      renderCategoriasInicial();
      closeNavSheet();
      const targetKey = b.dataset.navSub ? 'sub:' + b.dataset.navSub : id;
      const dest = id === 'all'
        ? $('menuAnchor')
        : [...$('accordion').querySelectorAll('[data-acc-toggle]')].find(x => x.dataset.accToggle === targetKey);
      (dest || $('menuAnchor')).scrollIntoView({ behavior: 'smooth', block: 'start' });
    }));
    $('navSheet').classList.remove('hidden');
    document.body.style.overflow = 'hidden';
  }
  window.closeNavSheet = () => { $('navSheet').classList.add('hidden'); document.body.style.overflow = ''; };


  const params = new URLSearchParams(location.search);
  let origen = (params.get('tipo') || params.get('origen') || (params.get('m') ? 'mesa' : 'pickup')).toLowerCase();
  if (!['mesa','habitacion','pickup'].includes(origen)) origen = 'pickup';
  const mesaId = params.get('id') || params.get('m') || params.get('mesa') || '';
  const mesaToken = params.get('t') || params.get('token') || '';

  const S = {
    config: null, catalogo: null, mesas: [], habitaciones: [],
    catId: 'all', catKind: 'all', subId: null, cart: [], metodo: 'pv_caja', pagoMovilIdx: 0,
    pedidoId: null, pedido: null, poll: null, search: '', vistaInicial: true, busquedaDesdeInicio: false,
    abiertas: new Set(),
  };

  const BASE = (() => {
    const p = location.pathname;
    if (p.endsWith('/')) return p.slice(0, -1);
    if (p.endsWith('/index.html')) return p.slice(0, -'/index.html'.length);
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
    $('backLink').classList.toggle('hidden', view === 'viewCatalog');
    $('fabNav').classList.toggle('hidden', view !== 'viewCatalog');
    if (view !== 'viewCatalog') closeNavSheet();
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }
  window.showCatalog = () => { stopPoll(); show('viewCatalog'); };
  window.showCart = () => { renderCart(); show('viewCart'); };
  window.showCheckout = () => { if (!S.cart.length) return; renderCheckout(); show('viewCheckout'); };

  function cartTotal() { return S.cart.reduce((s, i) => s + i.precio * i.cantidad, 0); }
  function cartCount() { return S.cart.reduce((s, i) => s + i.cantidad, 0); }
  function syncBar() {
    const n = cartCount();
    const narrow = window.innerWidth <= 420;
    $('cartBadge').textContent = !n ? '' : (narrow ? ('· ' + n) : ('· ' + n + ' · ' + fmtUsd(cartTotal())));
    const btn = $('openCartBtn');
    if (btn) btn.firstChild.textContent = (window.innerWidth <= 340 ? 'Pedido ' : 'Ver pedido ');
  }
  window.addEventListener('resize', syncBar);

  function safeImg(u) {
    if (!u) return null;
    const s = String(u).trim();
    return /^(https?:\/\/|\/)/i.test(s) ? s : null;
  }

  /// Solo imagen propia del plato/producto; si no tiene, se muestra texto.
  function imagenDeItem(item) {
    return safeImg(item.imagen_url) || safeImg(item.imagen);
  }
  function subPadrePosId(sub) { return sub.pos_categoria_padre_id || sub.categoria_padre_id || null; }

  function catsDisponibles() {
    const c = S.catalogo; if (!c) return [];
    const pos = c.categorias.map(x => ({...x, _kind:'pos'}));
    const platosRaiz = c.subcategorias
      .filter(s => !s.plato_categoria_padre_id && !subPadrePosId(s))
      .map(s => ({ id: 'sc:'+s.id, _subId: s.id, nombre: s.nombre, color: s.color, _kind:'plato_raiz' }));
    return [...pos, ...platosRaiz];
  }
  function subsDeCategoriaPos(catPosId) {
    const c = S.catalogo; if (!c) return [];
    return c.subcategorias.filter(s => !s.plato_categoria_padre_id && subPadrePosId(s) === catPosId);
  }
  function subsHijas(subId) {
    const c = S.catalogo; if (!c) return [];
    return c.subcategorias.filter(s => s.plato_categoria_padre_id === subId);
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
    return c.platos.filter(p => !p.es_contorno);
  }

  function itemsDeVista() {
    const c = S.catalogo; if (!c) return [];
    const platos = platosMenu();
    let items;
    if (S.catId === 'all') {
      items = [...c.productos, ...platos];
    } else if (S.catKind === 'plato_raiz') {
      const raizId = Number(String(S.catId).replace('sc:',''));
      const subId = S.subId || raizId;
      items = platosDeSubArbolFiltrado(subId, platos);
    } else {
      const subs = subsDeCategoriaPos(S.catId);
      if (S.subId) {
        items = platosDeSubArbolFiltrado(S.subId, platos);
      } else {
        const prods = c.productos.filter(p => p.categoria_id === S.catId);
        let platosOut = [];
        if (subs.length) {
          const all = new Set();
          subs.forEach(s => platosDeSubArbolFiltrado(s.id, platos).forEach(p => all.add(p.id)));
          platosOut = platos.filter(p => all.has(p.id));
        } else {
          platosOut = platos.filter(p => p.categoria_id === S.catId);
        }
        items = [...prods, ...platosOut];
      }
    }
    const q = S.search.trim().toLowerCase();
    if (q) items = items.filter(it => (it.nombre||'').toLowerCase().includes(q) || (it.descripcion||'').toLowerCase().includes(q));
    return items;
  }

  function renderCats() {
    const el = $('cats');
    $('accordion').classList.add('hidden');
    $('grid').classList.remove('hidden');
    el.classList.remove('hidden');
    const cats = catsDisponibles();
    const all = [{id:'all', nombre:'Todo', _kind:'all'}, ...cats];
    el.innerHTML = `<button class="cat" id="btnVolverCats">← Categorías</button>` + all.map(c => {
      const active = S.catId === c.id;
      return `<button class="cat ${active?'active':''}" data-id="${esc(String(c.id))}" data-kind="${c._kind||'pos'}">${esc(c.nombre)}</button>`;
    }).join('');
    $('btnVolverCats').addEventListener('click', renderCategoriasInicial);
    el.querySelectorAll('[data-id]').forEach(b => b.addEventListener('click', () => {
      const kind = b.dataset.kind;
      const raw = b.dataset.id;
      if (raw === 'all') { S.catId = 'all'; S.subId = null; S.catKind = 'all'; }
      else if (kind === 'plato_raiz') { S.catId = raw; S.subId = Number(raw.replace('sc:','')); S.catKind = 'plato_raiz'; }
      else { S.catId = Number(raw); S.subId = null; S.catKind = 'pos'; }
      S.vistaInicial = false;
      S.busquedaDesdeInicio = false;
      renderCats(); renderGrid();
    }));
    renderSubCats();
  }

  function renderSubCats() {
    const el = $('subcats');
    if (S.catId === 'all') { el.innerHTML = ''; el.classList.add('hidden'); return; }

    if (S.catKind === 'plato_raiz') {
      const raizId = Number(String(S.catId).replace('sc:',''));
      const nivel1 = subsHijas(raizId);
      if (!nivel1.length) { el.innerHTML = ''; el.classList.add('hidden'); return; }
      let nivel = nivel1;
      let parentId = raizId;
      if (S.subId && S.subId !== raizId) {
        const hijos = subsHijas(S.subId);
        if (hijos.length) { nivel = hijos; parentId = S.subId; }
        else {
          const c = S.catalogo;
          const sel = c.subcategorias.find(s => s.id === S.subId);
          if (sel && sel.plato_categoria_padre_id) { nivel = subsHijas(sel.plato_categoria_padre_id); parentId = sel.plato_categoria_padre_id; }
        }
      }
      el.classList.remove('hidden');
      const canBack = (S.subId && S.subId !== raizId);
      const back = canBack ? `<button class="cat" data-sid="__back__">←</button>` : '';
      const chips = [{id:String(parentId), nombre:'Todos', _isTodos:true}, ...nivel.map(s=>({id:String(s.id), nombre:s.nombre, _isTodos:false}))];
      el.innerHTML = back + chips.map(s => {
        const active = s._isTodos ? (S.subId === parentId) : (S.subId === Number(s.id));
        return `<button class="cat ${active?'active':''}" data-sid="${esc(s.id)}">${esc(s.nombre)}</button>`;
      }).join('');
      el.querySelectorAll('[data-sid]').forEach(b => b.addEventListener('click', () => {
        const v = b.dataset.sid;
        if (v === '__back__') {
          const c = S.catalogo; const cur = c.subcategorias.find(s => s.id === S.subId);
          S.subId = (cur && cur.plato_categoria_padre_id) ? cur.plato_categoria_padre_id : raizId;
        } else { S.subId = Number(v); }
        renderSubCats(); renderGrid();
      }));
      return;
    }

    const raiz = subsDeCategoriaPos(S.catId);
    if (!raiz.length) { el.innerHTML = ''; el.classList.add('hidden'); return; }
    let nivel = raiz;
    let parentId = null;
    if (S.subId) {
      const hijos = subsHijas(S.subId);
      if (hijos.length) { nivel = hijos; parentId = S.subId; }
      else {
        const c = S.catalogo; const sel = c.subcategorias.find(s => s.id === S.subId);
        if (sel && sel.plato_categoria_padre_id) { nivel = subsHijas(sel.plato_categoria_padre_id); parentId = sel.plato_categoria_padre_id; }
        else { nivel = raiz; parentId = null; }
      }
    }
    el.classList.remove('hidden');
    const back = parentId ? `<button class="cat" data-sid="__back__">←</button>` : '';
    const todosVal = parentId ? String(parentId) : '';
    const all = [{id: todosVal, nombre: parentId ? 'Todos aquí' : 'Todos', _isTodos:true}, ...nivel.map(s=>({id:String(s.id), nombre:s.nombre, _isTodos:false}))];
    el.innerHTML = back + all.map(s => {
      const active = s._isTodos ? (S.subId === (parentId ?? null)) : (S.subId === Number(s.id));
      return `<button class="cat ${active?'active':''}" data-sid="${esc(s.id)}">${esc(s.nombre)}</button>`;
    }).join('');
    el.querySelectorAll('[data-sid]').forEach(b => b.addEventListener('click', () => {
      const v = b.dataset.sid;
      if (v === '__back__') {
        const c = S.catalogo; const cur = c.subcategorias.find(s => s.id === S.subId);
        S.subId = (cur && cur.plato_categoria_padre_id) ? cur.plato_categoria_padre_id : null;
      } else { S.subId = v === '' ? null : Number(v); }
      renderSubCats(); renderGrid();
    }));
  }
  function itemsDirectosDe(id, catKind, prof = 0) {
    const c = S.catalogo; if (!c) return [];
    if (catKind === 'pos') {
      if (prof === 0) return c.productos.filter(p => p.categoria_id === id);
      // Subcategorías bajo categoría POS: pueden tener productos O platos
      const prods = c.productos.filter(p => p.categoria_id === id);
      const platos = platosMenu().filter(p => p.categoria_id === id);
      return prods.length ? prods : platos;
    }
    if (catKind === 'plato_raiz') {
      return platosMenu().filter(p => p.categoria_id === id);
    }
    // Fallback: subcategoría sin árbol padre claro
    const prods = c.productos.filter(p => p.categoria_id === id);
    const platos = platosMenu().filter(p => p.categoria_id === id);
    return prods.length ? prods : platos;
  }

  function hijosDeNodo(cat, id) {
    if (cat._kind === 'plato_raiz') return subsHijas(id);
    if (id === cat.id) return subsDeCategoriaPos(id);
    return subsHijas(id);
  }

  function totalOpcionesNodo(cat, id, prof = 0) {
    if (prof > 5) return 0;
    const kind = prof === 0 ? cat._kind : (cat._kind === 'plato_raiz' ? 'plato_raiz' : 'pos');
    let n = itemsDirectosDe(id, kind, prof).length;
    for (const h of hijosDeNodo(cat, id)) n += totalOpcionesNodo(cat, h.id, prof + 1);
    return n;
  }

  function cardHTML(it) {
    const img = imagenDeItem(it);
    const meta = it.tipo === 'plato'
      ? (it.lleva_contornos ? 'Personalizable · elige contornos' : 'Plato de cocina')
      : (it.unidad_medida || 'Producto');
    const tasa = S.config?.tasa_bcv;
    return `
      <article class="card ${img ? '' : 'card-sin-imagen'}" data-open="${it.tipo}:${it.id}">
        ${img ? `<div class="card-media">
          <img src="${esc(img)}" alt="${esc(it.nombre)}" loading="lazy" referrerpolicy="no-referrer">
          <div class="overlay"></div>
          <div class="meta-float">${esc(meta)}</div>
        </div>` : ''}
        <div class="card-body">
          <h3 class="card-name">${esc(it.nombre)}</h3>
          <p class="card-desc">${esc(it.descripcion || (it.tipo==='plato' ? 'Preparado al momento con ingredientes frescos.' : 'Disponible para tu pedido.'))}</p>
          <div class="card-foot">
            <div>
              <div class="price">${fmtUsd(it.precio)}</div>
              ${tasa ? `<div class="price-bs">${fmtBs(it.precio * tasa)}</div>` : ''}
            </div>
            <button class="btn-add" data-add="${it.tipo}:${it.id}">+ Agregar</button>
          </div>
        </div>
      </article>`;
  }

  function bindCardEventos(container) {
    container.querySelectorAll('[data-add]').forEach(b => b.addEventListener('click', (e) => {
      e.stopPropagation();
      const [tipo, id] = b.dataset.add.split(':');
      onAddClick(tipo, Number(id));
    }));
    container.querySelectorAll('[data-open]').forEach(card => card.addEventListener('click', (e) => {
      if (e.target.closest('[data-add]')) return;
      const [tipo, id] = card.dataset.open.split(':');
      onAddClick(tipo, Number(id));
    }));
  }

  function estiloThumb(color) {
    const c = typeof color === 'string' ? color.trim() : '';
    if (!/^#(?:[0-9a-f]{3}|[0-9a-f]{6})$/i.test(c)) return '';
    const hex = c.length === 4
      ? '#' + [...c.slice(1)].map(x => x + x).join('')
      : c;
    const r = parseInt(hex.slice(1, 3), 16) / 255;
    const g = parseInt(hex.slice(3, 5), 16) / 255;
    const b = parseInt(hex.slice(5, 7), 16) / 255;
    const lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    const fg = lum > 0.62 ? '#2B2118' : '#FFFFFF';
    return ` style="background:${esc(hex)};color:${fg}"`;
  }

  function nodoAcordeonHTML({ key, cat, nodoId, nombre, descripcion, imagen, color, etiqueta, prof }) {
    const abierta = S.abiertas.has(key);
    const kind = prof === 0 ? cat._kind : (cat._kind === 'plato_raiz' ? 'plato_raiz' : 'pos');
    const directos = itemsDirectosDe(nodoId, kind, prof);
    const hijos = prof >= 5 ? [] : hijosDeNodo(cat, nodoId);
    const total = totalOpcionesNodo(cat, nodoId, prof);
    const img = prof === 0 ? safeImg(imagen) : null;
    const thumb = img
      ? `<img src="${esc(img)}" alt="" loading="lazy" referrerpolicy="no-referrer">`
      : esc((nombre || '?').slice(0, 1).toUpperCase());
    const thumbStyle = estiloThumb(color);
    let panel = '';
    if (abierta) {
      const productos = directos.length ? `
        ${hijos.length ? `<div class="acc-products-title">Productos de ${esc(nombre)}</div>` : ''}
        <div class="acc-grid">${directos.map(cardHTML).join('')}</div>` : '';
      const cuerpo = [
        hijos.length ? `<div class="acc-children">${hijos.map(h => nodoAcordeonHTML({
          key: 'sub:' + h.id, cat, nodoId: h.id, nombre: h.nombre,
          descripcion: h.descripcion || 'Subcategoría', imagen: h.imagen, color: h.color,
          etiqueta: 'subcategoría', prof: prof + 1,
        })).join('')}</div>` : '',
        productos,
        (!directos.length && !hijos.length) ? '<div class="acc-empty">No hay productos en esta selección.</div>' : '',
      ].join('');
      panel = `<div class="acc-panel">
        ${cuerpo}
        <div class="acc-close">
          <button class="pill pill-ghost" data-acc-close="${esc(key)}">↑ Recoger ${etiqueta}</button>
        </div>
      </div>`;
    }
    return `
      <section class="acc-group ${abierta ? 'open' : ''}" data-acc-group="${esc(key)}">
        <button class="acc-head" data-acc-toggle="${esc(key)}" aria-expanded="${abierta}">
          <span class="acc-thumb"${thumbStyle}>${thumb}</span>
          <span class="acc-info">
            <span class="acc-name">${esc(nombre)}</span>
            <span class="acc-desc">${esc(descripcion || 'Platos y productos disponibles')}</span>
          </span>
          <span class="acc-count">${total} ${total === 1 ? 'opción' : 'opciones'}</span>
          <span class="acc-chevron"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M6 9l6 6 6-6"/></svg></span>
        </button>
        ${panel}
      </section>`;
  }

  function renderCategoriasInicial() {
    // Acordeón anidado: categorías y subcategorías comparten la misma lógica.
    // Cada nivel se despliega hacia abajo, muestra su contenido (productos y
    // subcategorías hijas) y termina en «Recoger categoría/subcategoría».
    S.vistaInicial = true;
    S.busquedaDesdeInicio = false;
    const cats = catsDisponibles();
    $('cats').classList.add('hidden');
    $('subcats').classList.add('hidden');
    $('grid').classList.add('hidden');
    $('emptyCat').classList.add('hidden');
    const el = $('accordion');
    el.classList.remove('hidden');
    if (!cats.length) {
      el.innerHTML = '<div class="empty"><h3>No hay categorías disponibles</h3><p>Contacte al administrador para configurar el menú.</p></div>';
      return;
    }
    const y = window.scrollY;
    el.innerHTML = cats.map(cat => nodoAcordeonHTML({
      key: String(cat.id), cat,
      nodoId: cat._kind === 'plato_raiz' ? cat._subId : cat.id,
      nombre: cat.nombre,
      descripcion: cat.descripcion || 'Platos y productos disponibles',
      imagen: cat.imagen, color: cat.color, etiqueta: 'categoría', prof: 0,
    })).join('');
    window.scrollTo(0, y);
    el.querySelectorAll('[data-acc-toggle]').forEach(b => b.addEventListener('click', () => {
      const key = b.dataset.accToggle;
      if (S.abiertas.has(key)) S.abiertas.delete(key);
      else S.abiertas.add(key);
      renderCategoriasInicial();
    }));
    el.querySelectorAll('[data-acc-close]').forEach(b => b.addEventListener('click', () => {
      const key = b.dataset.accClose;
      S.abiertas.delete(key);
      renderCategoriasInicial();
      const head = [...el.querySelectorAll('[data-acc-toggle]')].find(x => x.dataset.accToggle === key);
      if (head) head.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
    }));
    bindCardEventos(el);
  }

  function renderGrid() {
    $('accordion').classList.add('hidden');
    $('grid').classList.remove('hidden');
    const items = itemsDeVista();
    $('emptyCat').classList.toggle('hidden', items.length !== 0);
    $('grid').innerHTML = items.map(cardHTML).join('');
    bindCardEventos($('grid'));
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
    openQuickModal(it, tipo, []);
  }

  function openQuickModal(it, tipo, conts) {
    $('mTitle').textContent = it.nombre;
    $('mDesc').textContent = it.descripcion || (tipo === 'plato' ? 'Preparado al momento.' : 'Disponible para tu pedido.');
    $('mOver').textContent = tipo === 'plato' ? 'Plato de cocina' : 'Producto';
    const img = imagenDeItem(it);
    const mImg = $('mImg');
    if (img) { mImg.src = img; mImg.style.display = 'block'; } else { mImg.removeAttribute('src'); mImg.style.display = 'none'; }
    $('mPrice').textContent = fmtUsd(it.precio);
    $('mBody').innerHTML = conts.length ? '' : `<div class="muted" style="font-size:13px">Se agregará a tu pedido.</div>`;
    // Selector de cantidad
    const qtyRow = $('mQtyRow');
    const qtyInput = $('mQtyInput');
    const qtyMinus = $('mQtyMinus');
    const qtyPlus = $('mQtyPlus');
    qtyInput.value = 1;
    qtyRow.style.display = 'flex';
    qtyMinus.onclick = () => { const v = Math.max(1, (Number(qtyInput.value)||1) - 1); qtyInput.value = v; };
    qtyPlus.onclick = () => { const v = Math.min(99, (Number(qtyInput.value)||1) + 1); qtyInput.value = v; };
    qtyInput.onchange = () => { const v = Math.max(1, Math.min(99, Number(qtyInput.value)||1)); qtyInput.value = v; };
    $('mAdd').textContent = 'Agregar al pedido';
    $('mAdd').onclick = () => {
      const cantidad = Math.max(1, Math.min(99, Number(qtyInput.value)||1));
      addToCart({ ...it, tipo, contornos: [], cantidad });
      closeModal();
    };
    $('modal').classList.remove('hidden');
  }

  function openContornosModal(plato, conts) {
    $('mTitle').textContent = plato.nombre;
    $('mDesc').textContent = plato.descripcion || 'Elige los contornos para acompañar tu plato.';
    $('mOver').textContent = 'Personaliza tu plato';
    const img = imagenDeItem(plato);
    const mImg = $('mImg');
    if (img) { mImg.src = img; mImg.style.display = 'block'; } else { mImg.removeAttribute('src'); mImg.style.display = 'none'; }
    $('mPrice').textContent = fmtUsd(plato.precio);
    const maxTotal = conts.reduce((s,c)=>s+Math.max(1,Number(c.max_seleccionar)||1),0);
    $('mBody').innerHTML = `
      <div style="font-size:14px;font-weight:700;color:var(--ink);margin-bottom:6px">Contornos</div>
      <div class="muted" style="font-size:13px;margin-bottom:10px">Puedes elegir hasta ${maxTotal} en total.</div>
      ${conts.map(c => `
        <div class="contorno-row">
          <span>${esc(c.nombre)}</span>
          <input type="number" min="0" max="${Math.max(1,Number(c.max_seleccionar)||1)}" value="0" data-cid="${c.id}">
        </div>`).join('')}`;
    // Selector de cantidad para el plato con contornos
    const qtyRow = $('mQtyRow');
    const qtyInput = $('mQtyInput');
    const qtyMinus = $('mQtyMinus');
    const qtyPlus = $('mQtyPlus');
    qtyInput.value = 1;
    qtyRow.style.display = 'flex';
    qtyMinus.onclick = () => { const v = Math.max(1, (Number(qtyInput.value)||1) - 1); qtyInput.value = v; };
    qtyPlus.onclick = () => { const v = Math.min(99, (Number(qtyInput.value)||1) + 1); qtyInput.value = v; };
    qtyInput.onchange = () => { const v = Math.max(1, Math.min(99, Number(qtyInput.value)||1)); qtyInput.value = v; };
    $('mAdd').textContent = 'Agregar al pedido';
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
      const cantidad = Math.max(1, Math.min(99, Number(qtyInput.value)||1));
      addToCart({ ...plato, tipo:'plato', contornos: elegidos, cantidad });
      closeModal();
    };
    $('modal').classList.remove('hidden');
  }
  function keyOf(it) { return it.tipo+':'+it.id+':'+JSON.stringify((it.contornos||[]).map(c=>[c.id,c.cantidad])); }

  function addToCart(it) {
    const k = keyOf(it);
    const qty = Number(it.cantidad) || 1;
    const ex = S.cart.find(x => x._k === k);
    if (ex) ex.cantidad += qty; else S.cart.push({ _k:k, tipo:it.tipo, id:it.id, nombre:it.nombre, precio:Number(it.precio)||0, cantidad:qty, contornos: it.contornos||[], descripcion: it.descripcion||'' });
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
        <div class="cart-thumb">${esc((it.nombre||'?').slice(0,1).toUpperCase())}</div>
        <div style="flex:1;min-width:0">
          <div class="cart-name">${esc(it.nombre)}</div>
          <div class="cart-meta">${fmtUsd(it.precio)} c/u</div>
          ${cont?`<div class="cart-note">Contornos: ${cont}</div>`:''}
          <div class="qty">
            <button class="qbtn" onclick="changeQty('${it._k}',-1)" aria-label="Restar">−</button>
            <strong>${it.cantidad}</strong>
            <button class="qbtn" onclick="changeQty('${it._k}',1)" aria-label="Sumar">+</button>
          </div>
        </div>
        <div class="cart-line-price">
          <div class="p">${fmtUsd(it.precio*it.cantidad)}</div>
          <button class="rm" onclick="changeQty('${it._k}',-999)">Quitar</button>
        </div>
      </div>`;
    }).join('');
    const total = cartTotal(); const tasa = S.config?.tasa_bcv; const n = cartCount();
    $('sumCount').textContent = String(n);
    $('sumUsd').textContent = fmtUsd(total);
    $('sumBs').textContent = tasa ? fmtBs(total*tasa) : '—';
    $('sumTotal').textContent = fmtUsd(total);
    $('btnToCheckout').disabled = S.cart.length === 0;
    $('cartSubtitle').textContent = n ? `${n} ${n===1?'producto':'productos'} en tu pedido.` : 'Revisa tus productos antes de continuar.';
  }
  function renderOrigenInfo() {
    const info = $('origenInfo');
    if (origen === 'mesa') {
      info.innerHTML = `<span class="chip">Mesa ${esc(mesaId || '?')}</span> <span class="muted" style="font-size:13px;margin-left:8px">Tu pedido se enviará a esta mesa.</span>`;
      $('habWrap').classList.add('hidden');
    } else if (origen === 'habitacion') {
      info.innerHTML = `<span class="chip">Habitación</span> <span class="muted" style="font-size:13px;margin-left:8px">Selecciona tu habitación para la entrega.</span>`;
      $('habWrap').classList.remove('hidden');
      const sel = $('fHabitacion');
      sel.innerHTML = '<option value="">Selecciona una habitación</option>' +
        S.habitaciones.map(h => `<option value="${h.id}">Hab. ${esc(h.numero)}${h.tipo?(' · '+esc(h.tipo)):''}</option>`).join('');
    } else {
      info.innerHTML = `<span class="chip">Para recoger / consumo</span> <span class="muted" style="font-size:13px;margin-left:8px">Te avisaremos cuando esté listo.</span>`;
      $('habWrap').classList.add('hidden');
    }
  }

  function renderPayMethods() {
    const cfg = S.config || {}; const m = cfg.metodos_pago || {};
    const methods = [
      { id:'pago_movil', label:'Pago Móvil', enabled: !!m.pago_movil?.habilitado, sub: m.pago_movil?.habilitado ? 'Te mostraremos los datos para transferir cuando aceptemos tu pedido.' : 'No disponible por ahora.' },
      { id:'binance', label:'Binance Pay', enabled: false, sub: 'Pendiente de implementación.' },
      { id:'pv_caja', label:'Pago en caja / Punto', enabled: true, sub: 'Pagas al recibir o en caja, tras la confirmación.' },
      { id:'otros', label:'Otros métodos de pago', enabled: !!m.otros?.habilitado,
        sub: m.otros?.habilitado ? 'Coordina por WhatsApp: saldo a favor o cuenta pendiente en la habitación.' : 'No disponible por ahora.' },
    ];
    if (!methods.find(x=>x.id===S.metodo && x.enabled)) S.metodo = methods.find(x=>x.enabled)?.id || 'pv_caja';
    $('payMethods').innerHTML = methods.map(x => `
      <div class="pm ${S.metodo===x.id?'sel':''} ${!x.enabled?'off':''}" data-pm="${x.id}" data-enabled="${x.enabled?'1':'0'}">
        <div class="pm-title">${esc(x.label)} ${x.id==='binance'?'<span class="pm-badge">Próximamente</span>':''}</div>
        <small>${esc(x.sub)}</small>
      </div>`).join('');
    $('payMethods').querySelectorAll('[data-pm]').forEach(el => el.addEventListener('click', () => {
      if (el.dataset.enabled !== '1') return;
      S.metodo = el.dataset.pm; renderPayMethods();
    }));
    renderPayDetail();
  }

  /// En checkout solo se elige el método: los datos de pago se revelan hasta
  /// que el POS acepte el pedido (evita pagos antes de la confirmación).
  function renderPayDetail() {
    const label = S.metodo === 'pago_movil' ? 'Pago Móvil'
      : S.metodo === 'binance' ? 'Binance Pay'
        : S.metodo === 'otros' ? 'Otros métodos de pago' : 'Pago en caja / Punto';
    const note = $('payWaitNote');
    if (note) note.textContent = `Método elegido: ${label}. Los datos y el monto para pagar aparecerán aquí cuando tu pedido sea aceptado.`;
  }

  function renderCheckout() {
    renderOrigenInfo();
    renderPayMethods();
    const total = cartTotal(); const tasa = S.config?.tasa_bcv;
    $('checkoutTotal').textContent = fmtUsd(total);
    $('checkoutBs').textContent = tasa ? fmtBs(total*tasa) : '—';
    $('checkoutItems').innerHTML = S.cart.map(it => {
      const cont = (it.contornos||[]).map(c=>c.nombre).join(', ');
      return `<div class="sum-row" style="align-items:flex-start"><span style="color:var(--ink)"><strong style="font-variant-numeric:tabular-nums">${it.cantidad}×</strong> ${esc(it.nombre)}${cont?`<div class="muted" style="font-size:11px;margin-top:2px">${esc(cont)}</div>`:''}</span><span>${fmtUsd(it.precio*it.cantidad)}</span></div>`;
    }).join('');
  }
  async function placeOrder() {
    const err = $('checkoutError');
    err.classList.add('hidden'); err.textContent = '';
    const nombre = $('fNombre').value.trim();
    const telefono = $('fTelefono').value.trim();
    const nota = $('fNota').value.trim();
    const habitacion_id = origen === 'habitacion' ? ($('fHabitacion').value || null) : null;

    if (!nombre) return showErr('Ingresa tu nombre.');
    if (!telefono || telefono.replace(/\D/g,'').length < 7) return showErr('Ingresa un teléfono válido.');
    if (origen === 'habitacion' && !habitacion_id) return showErr('Selecciona tu habitación.');
    if (!S.cart.length) return showErr('Tu carrito está vacío.');

    // El pedido se envía primero al POS y a WhatsApp; el pago se habilita
    // únicamente cuando el POS lo acepte.
    const payload = {
      origen,
      mesa_id: origen === 'mesa' ? (mesaId ? Number(mesaId) : null) : null,
      mesa_token: origen === 'mesa' ? mesaToken : null,
      habitacion_id: habitacion_id ? Number(habitacion_id) : null,
      cliente_nombre: nombre,
      cliente_telefono: telefono,
      nota_cliente: nota || null,
      metodo_pago: S.metodo,
      items: S.cart.map(it => ({
        tipo: it.tipo,
        id: it.id,
        cantidad: it.cantidad,
        contornos: (it.contornos || []).map(c => ({ id: c.id, cantidad: c.cantidad })),
      })),
    };

    const btn = $('btnPlace');
    btn.disabled = true; btn.textContent = 'Enviando...';
    try {
      const r = await api('/api/pedidos', { method: 'POST', body: JSON.stringify(payload) });
      const pedido = r.pedido || r;
      S.pedidoId = pedido.id || r.pedido_id;
      S.pedido = pedido;
      S.cart = []; syncBar(); renderCart();
      renderOk(pedido);
      show('viewOk');
      startPoll();
    } catch (e) {
      showErr(e.message || 'No se pudo enviar el pedido.');
    } finally {
      btn.disabled = false; btn.textContent = 'Enviar pedido para confirmación';
    }
  }

  function showErr(msg) {
    const err = $('checkoutError');
    err.textContent = msg; err.classList.remove('hidden');
    err.scrollIntoView({ block: 'center', behavior: 'smooth' });
  }

  function showOkPagoErr(msg) {
    const err = $('okPagoError');
    err.textContent = msg; err.classList.remove('hidden');
  }

  function renderOk(pedido) {
    const p = S.pedido = pedido || S.pedido || {};
    S.pedidoId = S.pedidoId || p.id || null;
    const estado = p.estado || 'nuevo';
    const total = Number(p.total_usd ?? S._lastTotal ?? 0);
    const tasa = p.tasa_bcv ?? S.config?.tasa_bcv;
    const bs = p.total_bs ?? (tasa ? total * tasa : null);

    $('okCodigo').textContent = '#' + (p.id || S.pedidoId || '—');
    $('okTotal').textContent = fmtUsd(total) + (bs ? ` / ${fmtBs(bs)}` : '');
    $('okItems').innerHTML = (S._lastItems || []).map(it => `
      <div class="order-line">
        <div><div><strong style="font-variant-numeric:tabular-nums">${it.cantidad}×</strong> ${esc(it.nombre)}</div>${it.contornos?.length?`<div class="n">${esc(it.contornos.map(c=>c.nombre).join(', '))}</div>`:''}</div>
        <div style="font-weight:700;font-variant-numeric:tabular-nums">${fmtUsd(it.precio*it.cantidad)}</div>
      </div>`).join('') || '<div class="muted" style="padding:12px 0">Pedido enviado.</div>';

    const icon = $('okIcon'), title = $('okTitle'), lead = $('okLead');
    const wait = $('okWaitBanner'), reject = $('okRejectBanner');
    const tel = p.cliente_telefono || '';
    if (estado === 'rechazado' || estado === 'cancelado') {
      icon.className = 'ok-icon reject';
      icon.innerHTML = '<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><path d="M18 6L6 18M6 6l12 12"/></svg>';
      title.textContent = 'Pedido rechazado';
      lead.textContent = 'Tu pedido ha sido rechazado. Nos comunicaremos contigo para darte las indicaciones necesarias.';
      wait.classList.add('hidden');
      reject.classList.remove('hidden');
      reject.textContent = tel
        ? `Nos comunicaremos contigo al ${tel} para darte las indicaciones necesarias.`
        : 'Nos comunicaremos contigo al número indicado para darte las indicaciones necesarias.';
    } else if (estado === 'aceptado') {
      icon.className = 'ok-icon';
      icon.innerHTML = '<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><path d="M20 6L9 17l-5-5"/></svg>';
      title.textContent = '¡Pedido aceptado!';
      lead.textContent = 'Tu pedido fue aceptado. Ya puedes proceder con el pago.';
      wait.classList.add('hidden');
      reject.classList.add('hidden');
    } else {
      icon.className = 'ok-icon wait';
      icon.innerHTML = '<div class="ok-spinner"></div>';
      title.textContent = 'Esperando confirmación';
      lead.textContent = 'Enviamos tu pedido al POS y por WhatsApp. Espera unos minutos mientras confirmamos tu pedido.';
      wait.classList.remove('hidden');
      reject.classList.add('hidden');
    }

    let estadoTxt = estadoLabel(estado);
    if (estado === 'aceptado') {
      const pe = p.pago_estado || 'pendiente';
      estadoTxt += pe === 'confirmado' ? ' · Pagado'
        : pe === 'reportado' ? ' · Pago reportado'
          : esOtrosMetodo(p) ? ' · Coordinar por WhatsApp' : ' · Pendiente de pago';
    }
    $('okEstado').textContent = estadoTxt;
    renderTrack(estado);
    renderOkPago(p);
  }

  function esOtrosMetodo(p) {
    return p.metodo_pago === 'otros' || p.pago_detalle?.metodo_web === 'otros';
  }

  function ubicacionPedido(p) {
    if (p.origen === 'habitacion') return `Habitación ${p.habitacion_numero || p.habitacion_id || ''}`.trim();
    if (p.origen === 'mesa') return `Mesa ${p.mesa_numero || p.mesa_id || ''}`.trim();
    return 'Para recoger / consumo';
  }

  function mensajeWhatsappOtros(p) {
    const total = Number(p.total_usd ?? S._lastTotal ?? 0);
    const tasa = p.tasa_bcv ?? S.config?.tasa_bcv;
    const bs = p.total_bs ?? (tasa ? total * tasa : null);
    return [
      `Hola, soy ${p.cliente_nombre || ''}. Acabo de enviar el pedido web #${p.id || S.pedidoId}.`,
      `Total: ${fmtUsd(total)}${bs ? ' / ' + fmtBs(bs) : ''}`,
      `Ubicación: ${ubicacionPedido(p)}`,
      '',
      'Quisiera indicar cómo cancelar:',
      '1) Usar saldo a favor que tengo en la habitación.',
      '2) Dejarlo como cuenta pendiente (deuda) en la habitación para pagar después.',
      '3) Otro método de pago.',
    ].join('\n');
  }

  function urlWhatsappOtros(p) {
    const base = p.pago_detalle?.whatsapp_url || S.config?.metodos_pago?.otros?.whatsapp_url;
    if (!base) return null;
    const sep = base.includes('?') ? '&' : '?';
    return `${base}${sep}text=${encodeURIComponent(mensajeWhatsappOtros(p))}`;
  }

  function renderOkPago(p) {
    const box = $('okPagoBox');
    if (p.estado !== 'aceptado') { box.classList.add('hidden'); return; }
    box.classList.remove('hidden');
    $('okPagoError').classList.add('hidden');

    const total = Number(p.total_usd ?? S._lastTotal ?? 0);
    const tasa = p.tasa_bcv ?? S.config?.tasa_bcv;
    const bs = p.total_bs ?? (tasa ? total * tasa : null);
    const det = $('okPagoDetail');
    const refWrap = $('okRefWrap');
    const btn = $('btnReportarPago');
    const status = $('okPagoStatus');
    const pe = p.pago_estado || 'pendiente';

    if (esOtrosMetodo(p)) {
      const url = urlWhatsappOtros(p);
      det.innerHTML = `<div class="row"><span class="k">Método</span><span class="v">Otros métodos de pago</span></div>
        <div class="row"><span class="k">Total</span><span class="v" style="color:var(--amber)">${fmtUsd(total)}${bs?` · ${fmtBs(bs)}`:''}</span></div>
        <div class="row"><span class="k">Ubicación</span><span class="v">${esc(ubicacionPedido(p))}</span></div>`;
      refWrap.classList.add('hidden'); btn.classList.add('hidden');
      if (pe === 'confirmado') {
        status.textContent = '✅ Pago confirmado. ¡Gracias!';
        return;
      }
      status.textContent = 'Abre el chat de WhatsApp con el restaurante para indicar si usarás saldo a favor o dejarás cuenta pendiente en la habitación.';
      if (url) {
        det.insertAdjacentHTML('beforeend', `
          <div style="margin-top:14px">
            <a class="btn-full btn-wa" id="btnOtrosWhatsapp" href="${esc(url)}" target="_blank" rel="noopener noreferrer">
              <svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12.04 2C6.58 2 2.13 6.45 2.13 11.91c0 1.75.46 3.45 1.32 4.95L2 22l5.25-1.38a9.9 9.9 0 0 0 4.79 1.22h.01c5.46 0 9.91-4.45 9.91-9.91 0-2.65-1.03-5.14-2.9-7.01A9.82 9.82 0 0 0 12.04 2Zm0 18.1h-.01a8.2 8.2 0 0 1-4.18-1.14l-.3-.18-3.11.82.83-3.03-.2-.31a8.18 8.18 0 0 1-1.26-4.35c0-4.52 3.68-8.2 8.21-8.2a8.15 8.15 0 0 1 5.8 2.4 8.16 8.16 0 0 1 2.4 5.81c0 4.52-3.68 8.18-8.18 8.18Zm4.5-6.13c-.25-.12-1.46-.72-1.69-.8-.22-.09-.39-.12-.55.12-.17.25-.63.8-.77.97-.14.17-.28.19-.53.07-.25-.13-1.04-.38-1.98-1.22-.73-.65-1.22-1.46-1.36-1.71-.14-.25-.02-.38.11-.5.11-.11.25-.28.37-.42.13-.14.17-.25.25-.42.08-.17.04-.31-.02-.44-.06-.12-.55-1.33-.75-1.82-.2-.48-.4-.41-.55-.42h-.47c-.16 0-.42.06-.64.31-.22.25-.84.82-.84 2s.86 2.32.98 2.48c.12.17 1.69 2.58 4.09 3.62.57.25 1.02.39 1.37.5.58.18 1.1.16 1.52.1.46-.07 1.46-.6 1.67-1.18.2-.58.2-1.08.14-1.18-.06-.1-.22-.16-.47-.28Z"/></svg>
              Abrir WhatsApp para coordinar el pago
            </a>
            <div class="wa-msg">${esc(mensajeWhatsappOtros(p))}</div>
          </div>`);
      } else {
        det.insertAdjacentHTML('beforeend', '<div class="alert alert-err" style="margin-top:12px">El enlace de WhatsApp no está configurado. Comunícate con el local.</div>');
      }
      return;
    }

    if (p.metodo_pago === 'pago_movil') {
      const cuentas = S.config?.metodos_pago?.pago_movil?.cuentas || [];
      const c = cuentas[S.pagoMovilIdx] || cuentas[0];
      if (!c) {
        det.innerHTML = '<div class="row"><span class="v">Datos de pago no disponibles. Comunícate con el local.</span></div>';
        refWrap.classList.add('hidden'); btn.classList.add('hidden');
        status.textContent = '';
        return;
      }
      det.innerHTML = `
        ${cuentas.length > 1 ? `<div class="field" style="margin-bottom:10px"><label>Cuenta destino</label><select class="input" id="okCuentaSel">${cuentas.map((x,i)=>`<option value="${i}" ${i===S.pagoMovilIdx?'selected':''}>${esc(x.banco||'Banco')} · ${esc(x.telefono||x.cedula||'')}</option>`).join('')}</select></div>` : ''}
        <div class="row"><span class="k">Banco</span><span class="v">${esc(c.banco||'-')}</span></div>
        <div class="row"><span class="k">Teléfono</span><span class="v">${esc(c.telefono||'-')}${c.telefono?`<button class="copy-btn" data-copy="${esc(c.telefono)}">Copiar</button>`:''}</span></div>
        <div class="row"><span class="k">Cédula / RIF</span><span class="v">${esc(c.cedula||'-')}${c.cedula?`<button class="copy-btn" data-copy="${esc(c.cedula)}">Copiar</button>`:''}</span></div>
        <div class="row"><span class="k">Titular</span><span class="v">${esc(c.titular||'-')}</span></div>
        <div class="row" style="border-top:1px solid var(--line);margin-top:8px;padding-top:10px"><span class="k">Monto a transferir</span><span class="v" style="color:var(--amber)">${bs ? fmtBs(bs) : fmtUsd(total)}</span></div>
        ${bs ? `<div class="row"><span class="k">Equivalente</span><span class="v">${fmtUsd(total)} (tasa ${Number(tasa).toLocaleString('es-VE',{minimumFractionDigits:2,maximumFractionDigits:2})})</span></div>` : ''}`;
      const sel = document.getElementById('okCuentaSel');
      if (sel) sel.addEventListener('change', () => { S.pagoMovilIdx = Number(sel.value)||0; renderOkPago(p); });
      det.querySelectorAll('[data-copy]').forEach(b => b.addEventListener('click', async () => {
        try { await navigator.clipboard.writeText(b.dataset.copy); const old=b.textContent; b.textContent='Copiado'; setTimeout(()=>b.textContent=old,1200); } catch {}
      }));

      if (pe === 'confirmado') {
        refWrap.classList.add('hidden'); btn.classList.add('hidden');
        status.textContent = '✅ Pago confirmado. ¡Gracias!';
      } else {
        refWrap.classList.remove('hidden'); btn.classList.remove('hidden');
        $('okRef').value = p.pago_ref || $('okRef').value || '';
        btn.textContent = pe === 'reportado' ? 'Actualizar referencia' : 'Reportar pago';
        status.textContent = pe === 'reportado'
          ? `Referencia reportada${p.pago_ref ? ': ' + p.pago_ref : ''}. El POS confirmará tu pago en breve.`
          : 'Realiza la transferencia por el monto indicado y reporta la referencia.';
      }
    } else {
      det.innerHTML = `<div class="row"><span class="k">Pago</span><span class="v">En caja / punto al recibir</span></div>
        <div class="row"><span class="k">Total</span><span class="v" style="color:var(--amber)">${fmtUsd(total)}${bs?` · ${fmtBs(bs)}`:''}</span></div>`;
      refWrap.classList.add('hidden'); btn.classList.add('hidden');
      status.textContent = `Presenta el código #${p.id || S.pedidoId} al pagar en caja / punto.`;
    }
  }

  async function reportarPago() {
    const ref = $('okRef').value.trim();
    if (ref.length < 3) return showOkPagoErr('Ingresa la referencia de tu pago.');
    const btn = $('btnReportarPago');
    btn.disabled = true; btn.textContent = 'Enviando...';
    try {
      const r = await api(`/api/pedidos/${S.pedidoId}/pago`, {
        method: 'POST',
        body: JSON.stringify({ pago_ref: ref }),
      });
      renderOk({ ...(S.pedido || {}), ...(r.pedido || {}), pago_estado: r.pedido?.pago_estado || 'reportado' });
    } catch (e) {
      showOkPagoErr(e.message || 'No se pudo reportar el pago.');
      if (S.pedido) renderOkPago(S.pedido);
    } finally {
      btn.disabled = false;
    }
  }

  function estadoLabel(e) {
    const map = { nuevo:'En espera de confirmación', pendiente:'En espera de confirmación', aceptado:'Aceptado', en_preparacion:'En preparación', listo:'Listo', entregado:'Entregado', cancelado:'Cancelado', rechazado:'Rechazado' };
    return map[e] || e || 'En espera de confirmación';
  }

  function renderTrack(estado) {
    let idx = 0;
    if (estado === 'aceptado') idx = 1;
    else if (estado === 'en_preparacion') idx = 2;
    else if (estado === 'listo' || estado === 'entregado') idx = 3;
    const steps = $('okTrack').querySelectorAll('.track-step');
    steps.forEach((el, i) => el.classList.toggle('done', i <= idx));
  }

  function stopPoll() {
    if (S.poll) { clearInterval(S.poll); S.poll = null; }
  }

  async function pollOnce() {
    if (!S.pedidoId) return;
    try {
      const r = await api(`/api/pedidos/${S.pedidoId}`);
      if (r && r.pedido) {
        const p = r.pedido;
        renderOk(p);
        if (['rechazado','cancelado','entregado'].includes(p.estado) ||
            (p.estado === 'aceptado' && p.pago_estado === 'confirmado')) stopPoll();
      }
    } catch {}
  }

  function startPoll() {
    stopPoll();
    if (!S.pedidoId) return;
    S.poll = setInterval(pollOnce, 5000);
  }
  document.addEventListener('visibilitychange', () => { if (!document.hidden) pollOnce(); });
  function setOrigen(o) {
    // QR de mesa: mantener origen mesa (viene firmado)
    if (params.get('tipo') === 'mesa' || params.get('m') || params.get('mesa')) o = 'mesa';
    origen = o;
    document.querySelectorAll('#modeBox .mode-btn').forEach(b => b.classList.toggle('active', b.dataset.mode === o));
    const labels = { pickup:'Pedido para recoger / consumo', habitacion:'Servicio a habitación', mesa: mesaId ? `Servicio a mesa ${mesaId}` : 'Servicio a mesa' };
    $('heroOrigin').textContent = labels[o] || labels.pickup;
    $('heroChip').textContent = o === 'habitacion' ? 'Entrega a tu habitación' : (o === 'mesa' ? 'Entrega en mesa' : 'Retiro / consumo');
    const lockMesa = (params.get('tipo') === 'mesa' || params.get('m') || params.get('mesa'));
    const box = $('modeBox');
    if (box) {
      box.querySelectorAll('.mode-btn').forEach(b => { b.disabled = lockMesa && b.dataset.mode !== 'mesa'; b.style.opacity = (lockMesa && b.dataset.mode !== 'mesa') ? '.45' : ''; b.style.cursor = (lockMesa && b.dataset.mode !== 'mesa') ? 'not-allowed' : ''; });
    }
    renderOrigenInfo();
  }

  async function init() {
    $('brandBtn').addEventListener('click', () => show('viewCatalog'));
    $('openCartBtn').addEventListener('click', () => { renderCart(); show('viewCart'); });
    $('backLink').addEventListener('click', () => show('viewCatalog'));
    $('exploreBtn').addEventListener('click', () => $('menuAnchor').scrollIntoView({behavior:'smooth', block:'start'}));
    $('btnToCheckout').addEventListener('click', () => { if (S.cart.length) { renderCheckout(); show('viewCheckout'); } });
    $('btnPlace').addEventListener('click', () => {
      S._lastItems = S.cart.map(x => ({...x, contornos:[...(x.contornos||[])]}));
      S._lastTotal = cartTotal();
      placeOrder();
    });
    $('btnReportarPago').addEventListener('click', reportarPago);
    $('okRef').addEventListener('keydown', (e) => {
      if (e.key === 'Enter' && !$('btnReportarPago').classList.contains('hidden')) {
        e.preventDefault(); reportarPago();
      }
    });
    $('searchInput').addEventListener('input', (e) => {
      S.search = e.target.value || '';
      if (S.search) {
        S.busquedaDesdeInicio = true;
        S.vistaInicial = false;
        S.catId = 'all'; S.catKind = 'all'; S.subId = null;
        renderCats();
        renderGrid();
      } else if (S.busquedaDesdeInicio) {
        renderCategoriasInicial();
      } else if (!S.vistaInicial) {
        renderGrid();
      }
    });
    $('fabNav').addEventListener('click', openNavSheet);
    document.querySelectorAll('#modeBox .mode-btn').forEach(b => b.addEventListener('click', () => setOrigen(b.dataset.mode)));

    setOrigen(origen);
    syncBar();

    try {
      const [cfg, cat] = await Promise.all([api('/api/config'), api('/api/catalogo')]);
      S.config = cfg; S.catalogo = cat;
      const nombreNeg = (cfg && cfg.nombre_negocio) || 'La Posada de Daniel';
      document.title = `Menú · ${nombreNeg}`;
      $('brandName').textContent = nombreNeg;
      $('eyebrow').textContent = `${nombreNeg} · Restaurante 24 horas`;
      if (cfg && cfg.tasa_bcv) $('heroRate').textContent = `Bs ${Number(cfg.tasa_bcv).toLocaleString('es-VE',{minimumFractionDigits:2,maximumFractionDigits:2})} / USD`;
      if (cfg && cfg.nombre_negocio && $('footNote')) {
        $('footNote').textContent = `${cfg.nombre_negocio} · Precios en USD (Bs. según tasa BCV).`;
      }
      const count = (cat.productos||[]).length + (cat.platos||[]).length;
      $('menuSub').textContent = `${count} opciones disponibles. Elige una categoría o busca tu favorito.`;
      renderCategoriasInicial();
    } catch (e) {
      $('grid').innerHTML = `<div class="empty" style="grid-column:1/-1"><h3>No se pudo cargar el menú</h3><p>${esc(e.message||'Error de conexión.')}</p></div>`;
    }

    // habitaciones (solo si aplica)
    if (origen === 'habitacion') {
      try { const h = await api('/api/habitaciones'); S.habitaciones = h.habitaciones || []; renderOrigenInfo(); } catch {}
    } else {
      // precargar por si cambia a habitación
      api('/api/habitaciones').then(h => { S.habitaciones = h.habitaciones || []; }).catch(() => {});
    }
  }

  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeNavSheet(); });
  init();
})();
