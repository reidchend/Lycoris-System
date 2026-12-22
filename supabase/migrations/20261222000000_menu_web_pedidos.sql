-- Menú web / pedidos QR (bandeja). Ejecutar como postgres (propietario).
-- Crea tabla de pedidos web; no modifica pos_comandas.

CREATE TABLE IF NOT EXISTS public.menu_pedidos_web (
  id bigserial PRIMARY KEY,
  origen text NOT NULL CHECK (origen IN ('mesa', 'habitacion', 'pickup')),
  mesa_id bigint REFERENCES public.pos_mesas(id),
  habitacion_id bigint REFERENCES public.habitaciones(id),
  cliente_nombre text NOT NULL,
  cliente_telefono text NOT NULL,
  nota text,
  items_json jsonb NOT NULL DEFAULT '[]'::jsonb,
  total_usd numeric(12,2) NOT NULL DEFAULT 0,
  tasa_bcv numeric(12,4),
  total_bs numeric(14,2),
  metodo_pago text NOT NULL CHECK (metodo_pago IN ('pago_movil', 'binance', 'pv_caja')),
  pago_estado text NOT NULL DEFAULT 'pendiente'
    CHECK (pago_estado IN ('pendiente', 'reportado', 'confirmado', 'rechazado')),
  pago_ref text,
  pago_detalle jsonb,
  estado text NOT NULL DEFAULT 'nuevo'
    CHECK (estado IN ('nuevo', 'aceptado', 'rechazado', 'cancelado')),
  comanda_id bigint REFERENCES public.pos_comandas(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_menu_pedidos_web_estado_created
  ON public.menu_pedidos_web (estado, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_menu_pedidos_web_pago_estado
  ON public.menu_pedidos_web (pago_estado);
CREATE INDEX IF NOT EXISTS idx_menu_pedidos_web_mesa
  ON public.menu_pedidos_web (mesa_id);
CREATE INDEX IF NOT EXISTS idx_menu_pedidos_web_habitacion
  ON public.menu_pedidos_web (habitacion_id);

-- La app (control_app) necesita leer/escribir vía el mismo rol que usa el bot.
-- Ajustar el rol según el entorno si difiere.
GRANT SELECT, INSERT, UPDATE ON public.menu_pedidos_web TO control_app;
GRANT USAGE, SELECT ON SEQUENCE public.menu_pedidos_web_id_seq TO control_app;
