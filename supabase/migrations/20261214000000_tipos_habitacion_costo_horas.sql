-- Agregar costo por horas (OP) a tipos_habitacion
-- El costo actual (costo) se usa para modalidad noche
-- costo_horas se usa para modalidad horas (OP), por bloque configurado (ej. 3h)

BEGIN;

ALTER TABLE public.tipos_habitacion
  ADD COLUMN IF NOT EXISTS costo_horas numeric(12,2) NOT NULL DEFAULT 0;

-- Si ya existen tipos, inicializar costo_horas basado en costo actual dividido por 3 (bloque típico de 3h)
UPDATE public.tipos_habitacion
SET costo_horas = CASE
  WHEN costo > 0 THEN round(costo / 3, 2)
  ELSE 0
END
WHERE costo_horas = 0;

COMMIT;