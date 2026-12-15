-- Entrada anticipada y salida operativa a las 12:00
-- Ejecutar con el rol postgres; la app usa control_app en producción.
-- No ejecutar automáticamente desde la aplicación.

BEGIN;

ALTER TABLE public.tipos_habitacion
  ADD COLUMN IF NOT EXISTS costo_anticipada numeric(12,2) NOT NULL DEFAULT 0;

ALTER TABLE public.hosteleria_reservas
  ADD COLUMN IF NOT EXISTS entrada_anticipada integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS cargo_anticipada numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS excepcion_anticipada integer NOT NULL DEFAULT 0;

COMMENT ON COLUMN public.tipos_habitacion.costo_anticipada IS
  'Cargo único por entrada anticipada (llegada entre 06:00 y 12:00)';
COMMENT ON COLUMN public.hosteleria_reservas.entrada_anticipada IS
  '1 si la estancia aceptó entrada anticipada con salida al día siguiente a las 12:00';
COMMENT ON COLUMN public.hosteleria_reservas.cargo_anticipada IS
  'Monto del cargo por entrada anticipada efectivamente aplicado';
COMMENT ON COLUMN public.hosteleria_reservas.excepcion_anticipada IS
  '1 si se conservó la entrada anticipada pero se eximió el cargo';

COMMIT;
