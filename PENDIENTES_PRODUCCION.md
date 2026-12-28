# Pendientes de producción (DDL de PostgreSQL)

Este archivo lista los cambios de esquema de base de datos que deben aplicarse
manualemente en **PostgreSQL (producción)** con rol `postgres`, tal como lo
establece la política del proyecto:

> No ejecutar DDL/DML de producción sin autorización con rol `postgres`;
> debug = SQLite local, release = PostgreSQL obligatorio sin fallback
> silencioso a SQLite.

---

## Instrucciones para el agente (sesiones futuras)

Cuando se realicen cambios que requieran DDL en producción:

1. **Siempre revisar este archivo primero** (`PENDIENTES_PRODUCCION.md`) para ver si ya hay migraciones pendientes dejadas por otros entornos o sesiones anteriores.
2. **Antes de subir cambios** que requieran una nueva tabla/columna en PostgreSQL, agregar una entrada aquí con el DDL, la tabla afectada y el commit relacionado.
3. **No ejecutar el DDL en producción** como agente; solo documentarlo aquí. La ejecución debe ser hecha por alguien con rol `postgres` y autorización explícita.
4. **Una vez aplicado el DDL en producción**, **borrar el contenido de la entrada completada** (dejar el archivo vacío o sin la sección resuelta). **No borrar el archivo entero**; conservar el archivo para futuros pendientes.
5. Si hay múltiples pendientes, ejecutarlos en el orden en que aparecen en este archivo.

---

## Pendientes actuales

Ninguno. Todas las migraciones documentadas se han aplicado.
