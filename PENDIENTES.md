# Pendientes de migración (DDL de producción)

Este archivo lista los cambios de esquema de base de datos que deben aplicarse
manualmente en **PostgreSQL (producción)** con rol `postgres`, tal como lo
establece la política del proyecto:

> No ejecutar DDL/DML de producción sin autorización con rol `postgres`;
> debug = SQLite local, release = PostgreSQL obligatorio sin fallback
> silencioso a SQLite.

---

## Pendiente: `colchon_adicional` en `hosteleria_reservas`

**Afecta:** tabla `hosteleria_reservas`  
**Motivo:** Función de colchón adicional en check-in y renovación de estancias  
**Código relacionado:** commit `d267ba7` en `main`

### DDL a ejecutar (rol `postgres`):

```sql
ALTER TABLE hosteleria_reservas ADD COLUMN colchon_adicional INTEGER DEFAULT 0;
```

### Notas

- En modo debug (SQLite local) la columna se aplica automáticamente mediante
  `hostel_sqlite_schema.dart` y `hostel_sqlite_migration.dart` al abrir la
  base de datos.
- En producción el código de Dart ya está listo para guardar/leer el campo,
  pero fallará si la columna no existe en `hosteleria_reservas`.
- Una vez aplicado el DDL, verificar con:
  ```sql
  \d hosteleria_reservas
  ```
  y confirmar que aparece `colchon_adicional integer default 0`.

---

### Cómo agregar un nuevo pendiente

1. Agregar una entrada con el nombre de la tabla, el DDL SQL y el commit relacionado.
2. El DDL solo debe ejecutarse en PostgreSQL con rol `postgres`.
3. No agregar DDL de producción al código de Dart; solo el esquema SQLite de
   pruebas y la lógica de Dart.

---

### Instrucciones para el agente (sesiones futuras)

Cuando se realicen cambios que requieran DDL en producción:

1. **Siempre revisar este archivo primero** (`PENDIENTES.md`) para ver si ya hay migraciones pendientes dejadas por otros entornos o sesiones anteriores.
2. **Antes de subir cambios** que requieran una nueva tabla/columna en PostgreSQL, agregar una entrada aquí con el DDL, la tabla afectada y el commit relacionado.
3. **No ejecutar el DDL en producción** como agente; solo documentarlo aquí. La ejecución debe ser hecha por alguien con rol `postgres` y autorización explícita.
4. **Una vez aplicado el DDL en producción**, marcar la entrada como completada (o eliminarla) y confirmar que el código de Dart ya puede usar la nueva columna sin errores.
5. Si hay múltiples pendientes, ejecutarlos en el orden en que aparecen en este archivo.
