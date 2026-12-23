-- Add imagen_url column to platos table
-- Ejecutar como postgres (propietario)

ALTER TABLE public.platos ADD COLUMN IF NOT EXISTS imagen_url TEXT;

-- Comment: URL de la imagen del plato (guardada después de subir al servidor)
COMMENT ON COLUMN public.platos.imagen_url IS 'URL de la imagen del plato, guardada después de subir al servidor';