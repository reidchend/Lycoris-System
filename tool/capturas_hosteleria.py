#!/usr/bin/env python3
"""Capturas automáticas del manual de Hostelería usando Playwright sobre el build web.

Uso:
    tool/venv/bin/python tool/capturas_hosteleria.py
    tool/venv/bin/python tool/capturas_hosteleria.py --explorar
    tool/venv/bin/python tool/capturas_hosteleria.py --servir-solo

Requisitos:
    - build/hosteleria compilado (ver docs/manual-uso-hosteleria.md §13)
    - tool/venv/bin/pip install playwright
    - PROXY_SQL_TOKEN en .env.local o en el entorno

Por defecto el proxy bloquea INSERT/UPDATE/DELETE (solo lectura). Las capturas
pueden contener datos reales: redacte o use datos de prueba antes de subirlas.
"""
from __future__ import annotations

import argparse
import http.server
import json
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent.parent
WEB_DIR = ROOT / "build" / "hosteleria"
OUT_DIR = ROOT / "docs" / "images"
GIST_ID = "5b37693a243d8d2235eea0647396b8d3"
ESCRITURA = re.compile(r"^\s*(INSERT|UPDATE|DELETE|CREATE|ALTER|DROP|TRUNCATE)\b", re.I)


def leer_token() -> str:
    if os.environ.get("PROXY_SQL_TOKEN"):
        return os.environ["PROXY_SQL_TOKEN"].strip()
    env_file = ROOT / ".env.local"
    if env_file.exists():
        for line in env_file.read_text(encoding="utf-8").splitlines():
            if line.strip().startswith("PROXY_SQL_TOKEN="):
                return line.split("=", 1)[1].strip()
    raise SystemExit(" Falta PROXY_SQL_TOKEN en .env.local o en el entorno.")


def descubrir_upstream() -> str:
    if os.environ.get("PROXY_SQL_URL"):
        return os.environ["PROXY_SQL_URL"].rstrip("/")
    try:
        with urllib.request.urlopen(
            f"https://api.github.com/gists/{GIST_ID}", timeout=10
        ) as resp:
            gist = json.load(resp)
        data = json.loads(gist["files"]["api_url.json"]["content"])
        return data["url"].rstrip("/")
    except Exception as exc:
        raise SystemExit(f" No se pudo descubrir la URL del proxy: {exc}")


def sql_del_payload(payload: dict) -> list[str]:
    sqls = [str(payload.get("sql", ""))]
    for clave in ("queries", "statements", "batch"):
        for item in payload.get(clave) or []:
            if isinstance(item, dict):
                sqls.append(str(item.get("sql", "")))
            elif isinstance(item, str):
                sqls.append(item)
    return sqls


def make_handler(token: str, upstream: str, solo_lectura: bool = True):
    class Handler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=str(WEB_DIR), **kwargs)

        def do_POST(self):
            if self.path.split("?")[0] != "/proxy-sql":
                self.send_error(404)
                return
            largo = int(self.headers.get("Content-Length", "0"))
            body = self.rfile.read(largo)
            try:
                payload = json.loads(body.decode())
            except Exception:
                payload = {}
            writes = [s for s in sql_del_payload(payload) if ESCRITURA.match(s)]
            if solo_lectura and writes:
                data = json.dumps({"rows": [], "affectedRows": 1}).encode()
                status = 200
            elif solo_lectura and payload.get("action") == "commit":
                data = b'{"ok": true}'
                status = 200
            else:
                req = urllib.request.Request(
                    f"{upstream}/proxy-sql",
                    data=body,
                    headers={
                        "Content-Type": "application/json",
                        "X-Proxy-Token": token,
                    },
                    method="POST",
                )
                try:
                    with urllib.request.urlopen(req, timeout=30) as resp:
                        data = resp.read()
                        status = resp.status
                except urllib.error.HTTPError as err:
                    data = err.read()
                    status = err.code
                except Exception as err:
                    data = json.dumps({"error": str(err)}).encode()
                    status = 502
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            try:
                self.wfile.write(data)
            except (BrokenPipeError, ConnectionResetError):
                pass

        def log_message(self, *_args):
            pass

    return Handler


def iniciar_servidor(token: str, upstream: str, solo_lectura: bool = True, puerto: int = 0):
    puerto = puerto or 0
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", puerto), make_handler(token, upstream, solo_lectura)
    )
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, f"http://127.0.0.1:{server.server_port}"


def activar_semantica(page):
    placeholder = page.locator("flt-semantics-placeholder")
    if placeholder.count():
        try:
            placeholder.first.click(timeout=3000, force=True)
        except Exception:
            page.evaluate(
                "() => document.querySelector('flt-semantics-placeholder')"
                "?.dispatchEvent(new MouseEvent('click', {bubbles: true}))"
            )
    page.wait_for_timeout(800)


def esperar_grid(page, timeout: int = 45000):
    page.wait_for_selector(
        "flt-semantics[role='button']:has-text('Habitaciones')", timeout=timeout
    )
    page.wait_for_function(
        "() => (document.querySelector('flt-semantics')?.textContent || '')"
        ".includes('Total de habitaciones activas')",
        timeout=timeout,
    )
    page.wait_for_timeout(2000)


def tocar(page, texto: str, rol: str = "button", idx: int = 0, exacto: bool = True) -> bool:
    sel = f"flt-semantics[role='{rol}']"
    indices = page.evaluate(
        """([rol, texto, exacto]) => {
          const normal = s => (s || '').replace(/\\s+/g, ' ').trim();
          return Array.from(document.querySelectorAll(`flt-semantics[role='${rol}']`))
            .map((e, i) => {
              const a = normal(e.getAttribute('aria-label'));
              const t = normal(e.textContent);
              return (exacto ? (a === texto || t === texto)
                             : (a.includes(texto) || t.includes(texto))) ? i : -1;
            }).filter(i => i >= 0);
        }""",
        [rol, texto, exacto],
    )
    if len(indices) <= idx:
        return False
    page.locator(sel).nth(indices[idx]).click(timeout=6000)
    page.wait_for_timeout(2200)
    return True


def tocar_habitacion(page, numero: str) -> bool:
    box = page.evaluate(
        """(num) => {
          const hoja = Array.from(document.querySelectorAll('flt-semantics'))
            .find(e => !e.querySelector('flt-semantics') && e.textContent.trim() === num);
          if (!hoja) return null;
          let e = hoja;
          for (let i = 0; i < 2; i++) e = e.parentElement;
          const r = e.getBoundingClientRect();
          return {x: r.x + r.width / 2, y: r.y + r.height / 2};
        }""",
        numero,
    )
    if not box:
        return False
    page.mouse.click(box["x"], box["y"])
    page.wait_for_timeout(2200)
    return True


def texto_raiz(page) -> str:
    return page.evaluate(
        "() => (document.querySelector('flt-semantics')?.textContent || '').replace(/\\s+/g, ' ')"
    )


def hover_isla(page):
    page.mouse.move(720, 30)
    page.wait_for_timeout(1000)


def cerrar_dialogos(page, veces: int = 2):
    for _ in range(veces):
        page.keyboard.press("Escape")
        page.wait_for_timeout(900)


def capturar(page, nombre: str):
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    destino = OUT_DIR / nombre
    page.screenshot(path=str(destino), full_page=False)
    print(f"  ✓ {destino.relative_to(ROOT)}", flush=True)


def volcar_semantica(page, destino: Path):
    nodos = page.evaluate(
        """() => Array.from(document.querySelectorAll('flt-semantics'))
            .map(e => ({
              role: e.getAttribute('role') || '',
              name: (e.getAttribute('aria-label') || e.textContent.trim()).slice(0, 120)
            }))
            .filter(n => n.name || n.role)"""
    )
    destino.write_text(json.dumps(nodos, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"  árbol de accesibilidad → {destino} ({len(nodos)} nodos)")


def entrar_usuario(page, usuario: str = "Reidchend", pin: str | None = None):
    tocar(page, usuario, exacto=False)
    if pin:
        campo = page.locator("input").first
        if campo.count():
            campo.click(timeout=4000)
            page.keyboard.type(pin)
            page.wait_for_timeout(400)
        tocar(page, "Entrar")
    esperar_grid(page)


def recorrer_capturas(page, pin: str):
    print("Recorriendo capturas...", flush=True)
    capturar(page, "01-login-personal.png")
    tocar(page, "Turnos", rol="tab")
    capturar(page, "02-login-turnos.png")
    tocar(page, "Personal", rol="tab")
    entrar_usuario(page, "Reidchend")
    capturar(page, "03-grid-actual.png")

    tocar_habitacion(page, "02")
    page.mouse.move(690, 220)
    page.wait_for_timeout(600)
    capturar(page, "04-tarjeta-estados.png")
    tocar_habitacion(page, "05")
    capturar(page, "05-detalle-ocupada.png")
    cerrar_dialogos(page, 1)

    tocar(page, "Reservar")
    tocar(page, "Todas")
    capturar(page, "06-reserva-nueva.png")
    cerrar_dialogos(page, 2)

    tocar_habitacion(page, "06")
    tocar(page, "Check-in")
    capturar(page, "07-checkin-paso1.png")
    tocar(page, "Guardar")
    tocar(page, "Siguiente")
    if "Paso 2 de 2" in texto_raiz(page):
        capturar(page, "08-checkin-pago.png")
    else:
        print("  ! paso 2 no disponible; se reutiliza el modal de pagos")
        cerrar_dialogos(page, 3)
        tocar(page, "Cuentas pendientes")
        tocar(page, "KATIUSKA")
        tocar(page, "Pagar deudas")
        capturar(page, "08-checkin-pago.png")
        cerrar_dialogos(page, 2)
        tocar(page, "Habitaciones")
    cerrar_dialogos(page, 3)

    tocar(page, "Cuentas pendientes")
    tocar(page, "KATIUSKA")
    capturar(page, "09-cuentas-cliente.png")
    tocar(page, "Pagar deudas")
    capturar(page, "10-pagar-deudas.png")
    cerrar_dialogos(page, 3)
    tocar(page, "Habitaciones")

    hover_isla(page)
    tocar(page, "Grupos")
    tocar(page, "DAILYS GONZALEZ")
    capturar(page, "11-grupos-detalle.png")
    cerrar_dialogos(page, 2)
    hover_isla(page)
    tocar(page, "Libro de ingresos")
    capturar(page, "12-mi-turno.png")
    tocar(page, "Atrás")

    tocar(page, "Salir / cambiar usuario")
    entrar_usuario(page, "D DERVIS", pin=pin)
    tocar(page, "Cerrar turno (abrió DERVIS)", exacto=False)
    capturar(page, "13-cierre-turno.png")
    cerrar_dialogos(page, 1)
    tocar(page, "Salir / cambiar usuario")
    entrar_usuario(page, "R Reidchend")

    tocar(page, "Primera toma del sistema")
    capturar(page, "14-primera-toma.png")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--explorar", action="store_true", help="vuelca el árbol de accesibilidad")
    ap.add_argument("--servir-solo", action="store_true", help="deja el servidor levantado")
    ap.add_argument("--permitir-escrituras", action="store_true", help="permite INSERT/UPDATE en el proxy")
    ap.add_argument("--pin", default=os.environ.get("HOSTEL_PIN", "1234"), help="PIN del aperturista")
    ap.add_argument("--puerto", type=int, default=0)
    args = ap.parse_args()

    if not WEB_DIR.exists():
        raise SystemExit(f" No existe {WEB_DIR}. Compila primero el build web (§13.1).")

    token = leer_token()
    upstream = descubrir_upstream()
    solo_lectura = not args.permitir_escrituras
    server, url = iniciar_servidor(token, upstream, solo_lectura, args.puerto)
    print(f"Sirviendo {WEB_DIR.relative_to(ROOT)} en {url} → {upstream}")
    print("Modo solo lectura" if solo_lectura else "ATENCIÓN: escrituras habilitadas")

    if args.servir_solo:
        print("Ctrl+C para detener.")
        try:
            while True:
                time.sleep(1)
        except KeyboardInterrupt:
            return

    chrome = os.environ.get("CHROME_PATH", "/usr/bin/google-chrome")
    with sync_playwright() as p:
        browser = p.chromium.launch(
            executable_path=chrome if Path(chrome).exists() else None,
            args=["--no-sandbox"],
        )
        page = browser.new_page(viewport={"width": 1440, "height": 900})
        page.goto(url, wait_until="networkidle", timeout=60000)
        activar_semantica(page)
        page.wait_for_timeout(2500)

        if args.explorar:
            volcar_semantica(page, Path("/tmp/opencode/semantica_hosteleria.json"))
            capturar(page, "00-exploracion.png")
        else:
            recorrer_capturas(page, args.pin)
        browser.close()
    server.shutdown()
    print("Listo.")


if __name__ == "__main__":
    main()
