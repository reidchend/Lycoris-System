// Utilidades para vincular el `numero` de una habitación de Hostelería
// (ej. `'5'`, `'05'`) con el campo libre `ubicacion` de la tabla `activos`.
//
// En el inventario las habitaciones se han registrado de formas diversas:
// `'5'`, `'05'`, `'hab5'`, `'hab05'`, `'hab005'`, `'HAB05'`, `'Hab 5'`,
// `'habitación 5'`, etc. Todas deben reconocerse como la misma habitación.
//
// Para evitar falsos positivos, ubicaciones que no son de habitación como
// `'Piso 1'`, `'Cocina 2'` o `'Almacén 3'` NO se interpretan como número 1, 2 o 3.

final RegExp _patronUbicacionHabitacion =
    RegExp(r'^(?:hab(?:itaci[oó]n)?[\s_-]*)?([0-9]+)$');

/// Extrae el número de habitación entero (sin ceros a la izquierda) desde una
/// ubicación de inventario, o devuelve `null` si no representa una habitación.
int? numeroCanonicoUbicacion(String? ubicacion) {
  if (ubicacion == null) return null;
  final limpia = ubicacion.trim().toLowerCase();
  if (limpia.isEmpty) return null;
  final m = _patronUbicacionHabitacion.firstMatch(limpia);
  if (m == null) return null;
  return int.tryParse(m.group(1)!);
}

/// Indica si [ubicacion] de inventario corresponde a la habitación cuyo número
/// (texto de `Habitacion.numero`, ej. `'05'`) se pasa en [numeroHabitacion].
bool ubicacionCoincideHabitacion(String? ubicacion, String numeroHabitacion) {
  final nHab = numeroCanonicoUbicacion(numeroHabitacion);
  if (nHab == null) return false;
  return numeroCanonicoUbicacion(ubicacion) == nHab;
}

/// Expresión SQL de PostgreSQL equivalente a [numeroCanonicoUbicacion] sobre
/// la columna `a.ubicacion`.
///
/// Va envuelta en `CASE` para garantizar que PostgreSQL nunca ejecute el
/// `CAST` sobre valores no numéricos: el optimizador puede reordenar los
/// predicados de un `WHERE a AND b`, pero el `THEN` de un `CASE` solo se
/// evalúa cuando el `WHEN` se cumple.
const String sqlNumeroUbicacionHabitacion = r'''
CASE
  WHEN lower(trim(COALESCE(a.ubicacion, ''))) ~ '^(hab(itaci[oó]n)?[[:space:]_-]*)?[0-9]+$'
   AND length(regexp_replace(lower(trim(COALESCE(a.ubicacion, ''))), '[^0-9]', '', 'g')) <= 18
  THEN CAST(regexp_replace(lower(trim(COALESCE(a.ubicacion, ''))), '[^0-9]', '', 'g') AS bigint)
  ELSE NULL
END
''';
