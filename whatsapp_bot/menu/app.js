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
    pedidoId: null, poll: null, search: '', vistaInicial: true, busquedaDesdeInicio: false,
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
  window.showCatalog = () => show('viewCatalog');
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
      { id:'pago_movil', label:'Pago Móvil', enabled: !!m.pago_movil?.habilitado, sub: m.pago_movil?.habilitado ? 'Transfiere y reporta la referencia.' : 'No disponible por ahora.' },
      { id:'binance', label:'Binance Pay', enabled: false, sub: 'Pendiente de implementación.' },
      { id:'pv_caja', label:'Pago en caja / Punto', enabled: true, sub: 'Pagas al recibir o en caja.' },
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

  function renderPayDetail() {
    const cfg = S.config || {}; const m = cfg.metodos_pago || {};
    const total = cartTotal(); const tasa = cfg.tasa_bcv;
    const detail = $('payDetail');
    const refWrap = $('payMovilRefWrap');
    refWrap.classList.add('hidden');
    if (S.metodo === 'pago_movil' && m.pago_movil?.habilitado) {
      refWrap.classList.remove('hidden');
      const cuentas = m.pago_movil.cuentas || [];
      const c = cuentas[S.pagoMovilIdx] || cuentas[0];
      if (!c) { detail.classList.add('hidden'); detail.innerHTML=''; return; }
      detail.classList.remove('hidden');
      const bs = tasa ? fmtBs(total * tasa) : null;
      detail.innerHTML = `
        ${cuentas.length > 1 ? `<div class="field" style="margin-bottom:10px"><label>Cuenta destino</label><select class="input" id="pmCuentaSel">${cuentas.map((x,i)=>`<option value="${i}" ${i===S.pagoMovilIdx?'selected':''}>${esc(x.banco||'Banco')} · ${esc(x.telefono||x.cedula||'')}</option>`).join('')}</select></div>` : ''}
        <div class="row"><span class="k">Banco</span><span class="v">${esc(c.banco||'-')}</span></div>
        <div class="row"><span class="k">Teléfono</span><span class="v"><span id="pmTel">${esc(c.telefono||'-')}</span>${c.telefono?`<button class="copy-btn" data-copy="${esc(c.telefono)}">Copiar</button>`:''}</span></div>
        <div class="row"><span class="k">Cédula / RIF</span><span class="v"><span>${esc(c.cedula||'-')}</span>${c.cedula?`<button class="copy-btn" data-copy="${esc(c.cedula)}">Copiar</button>`:''}</span></div>
        <div class="row"><span class="k">Titular</span><span class="v">${esc(c.titular||'-')}</span></div>
        <div class="row" style="border-top:1px solid var(--line);margin-top:8px;padding-top:10px"><span class="k">Monto a transferir</span><span class="v" style="color:var(--amber)">${bs || fmtUsd(total)}</span></div>
        ${bs ? `<div class="row"><span class="k">Equivalente</span><span class="v">${fmtUsd(total)} (tasa ${Number(tasa).toLocaleString('es-VE',{minimumFractionDigits:2,maximumFractionDigits:2})})</span></div>` : ''}
        <p class="sum-note" style="margin-top:10px">Realiza el pago y envía el pedido. Puedes indicar la referencia ahora o al confirmar.</p>`;
      const sel = document.getElementById('pmCuentaSel');
      if (sel) sel.addEventListener('change', () => { S.pagoMovilIdx = Number(sel.value)||0; renderPayDetail(); });
      detail.querySelectorAll('[data-copy]').forEach(b => b.addEventListener('click', async () => {
        try { await navigator.clipboard.writeText(b.dataset.copy); const old=b.textContent; b.textContent='Copiado'; setTimeout(()=>b.textContent=old,1200); } catch {}
      }));
    } else if (S.metodo === 'pv_caja') {
      detail.classList.remove('hidden');
      const bs = tasa ? fmtBs(total * tasa) : null;
      detail.innerHTML = `<div class="row"><span class="k">Pago</span><span class="v">En caja / punto al recibir</span></div>
        <div class="row"><span class="k">Total</span><span class="v" style="color:var(--amber)">${fmtUsd(total)}${bs?` · ${bs}`:''}</span></div>`;
    } else {
      detail.classList.add('hidden'); detail.innerHTML = '';
    }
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
    const referencia = $('fRef').value.trim();
    const habitacion_id = origen === 'habitacion' ? ($('fHabitacion').value || null) : null;

    if (!nombre) return showErr('Ingresa tu nombre.');
    if (!telefono || telefono.replace(/\D/g,'').length < 7) return showErr('Ingresa un teléfono válido.');
    if (origen === 'habitacion' && !habitacion_id) return showErr('Selecciona tu habitación.');
    if (!S.cart.length) return showErr('Tu carrito está vacío.');

    const payload = {
      origen,
      mesa_id: origen === 'mesa' ? (mesaId ? Number(mesaId) : null) : null,
      mesa_token: origen === 'mesa' ? mesaToken : null,
      habitacion_id: habitacion_id ? Number(habitacion_id) : null,
      cliente_nombre: nombre,
      cliente_telefono: telefono,
      nota_cliente: nota || null,
      metodo_pago: S.metodo,
      pago_referencia: S.metodo === 'pago_movil' ? (referencia || null) : null,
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
      S.pedidoId = r.pedido_id;
      S.cart = []; syncBar(); renderCart();
      renderOk(r);
      show('viewOk');
      startPoll();
    } catch (e) {
      showErr(e.message || 'No se pudo enviar el pedido.');
    } finally {
      btn.disabled = false; btn.textContent = 'Enviar pedido';
    }
  }

  function showErr(msg) {
    const err = $('checkoutError');
    err.textContent = msg; err.classList.remove('hidden');
    err.scrollIntoView({ block: 'center', behavior: 'smooth' });
  }

  function renderOk(r) {
    $('okCodigo').textContent = '#' + (r.pedido_id || S.pedidoId || '—');
    const total = r.total_usd ?? (S._lastTotal || 0);
    const tasa = r.tasa_bcv ?? S.config?.tasa_bcv;
    $('okTotal').textContent = fmtUsd(total) + (tasa ? ` / ${fmtBs(total*tasa)}` : '');
    $('okEstado').textContent = estadoLabel(r.estado || 'pendiente');
    $('okLead').textContent = origen === 'mesa'
      ? 'Tu pedido fue enviado a la cocina. Te avisaremos por aquí cuando cambie de estado.'
      : origen === 'habitacion'
        ? 'Tu pedido fue enviado. Lo estamos preparando para llevarlo a tu habitación.'
        : 'Tu pedido fue enviado. Te confirmaremos cuando esté listo.';
    $('okItems').innerHTML = (S._lastItems || []).map(it => `
      <div class="order-line">
        <div><div><strong style="font-variant-numeric:tabular-nums">${it.cantidad}×</strong> ${esc(it.nombre)}</div>${it.contornos?.length?`<div class="n">${esc(it.contornos.map(c=>c.nombre).join(', '))}</div>`:''}</div>
        <div style="font-weight:700;font-variant-numeric:tabular-nums">${fmtUsd(it.precio*it.cantidad)}</div>
      </div>`).join('') || '<div class="muted" style="padding:12px 0">Pedido enviado.</div>';
    const pm = S.metodo === 'pago_movil' ? 'Pago Móvil' : (S.metodo === 'binance' ? 'Binance Pay' : 'Pago en caja / punto');
    $('okPagoNote').textContent = S.metodo === 'pago_movil'
      ? `Método: ${pm}. Si aún no enviaste la referencia, puedes reportarla al confirmar.`
      : `Método: ${pm}.`;
    renderTrack(r.estado || 'pendiente');
  }

  function estadoLabel(e) {
    const map = { pendiente:'Pendiente', aceptado:'Aceptado', en_preparacion:'En preparación', listo:'Listo', entregado:'Entregado', cancelado:'Cancelado', rechazado:'Rechazado' };
    return map[e] || e || 'Pendiente';
  }

  function renderTrack(estado) {
    const order = ['pendiente','aceptado','en_preparacion','listo','entregado'];
    // map aceptado -> paso 2 visually
    let idx = order.indexOf(estado);
    if (estado === 'aceptado' || estado === 'en_preparacion') idx = 1;
    else if (estado === 'listo') idx = 2;
    else if (estado === 'entregado') idx = 3;
    else idx = 0; // pendiente
    const steps = $('okTrack').querySelectorAll('.track-step');
    steps.forEach((el, i) => el.classList.toggle('done', i <= idx));
    $('okEstado').textContent = estadoLabel(estado);
  }

  function startPoll() {
    if (S.poll) clearInterval(S.poll);
    if (!S.pedidoId) return;
    S.poll = setInterval(async () => {
      try {
        const r = await api(`/api/pedidos/${S.pedidoId}`);
        if (r && r.pedido) {
          renderTrack(r.pedido.estado);
          $('okEstado').textContent = estadoLabel(r.pedido.estado);
          if (['entregado','cancelado','rechazado'].includes(r.pedido.estado)) { clearInterval(S.poll); S.poll = null; }
        }
      } catch {}
    }, 8000);
  }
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
