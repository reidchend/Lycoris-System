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

1. **Siempre revisar este archivo primero** (`PENDIENTES_PRODUCCION.md`) para ver si ya hay migraciones pendientes dejadas por otros envíos o sesiones anteriores.
2. **Antes de subir cambios** que requieran una nueva tabla/columna en PostgreSQL, agregar una entrada aquí con el DDL, la tabla afectada y el commit relacionado.
3. **No ejecutar el DDL en producción** como agente; solo documentarlo aquí. La ejecución debe ser hecha por alguien con rol `postgres` y autorización explícita.
4. **Una vez aplicado el DDL en producción**, **borrar el contenido de la entrada completada** (dejar el archivo vacío o sin la sección resuelta). **No borrar el archivo entero**; conservar el archivo para futuros pendientes.
5. Si hay múltiples pendientes, ejecutarlos en el orden en que aparecen en este archivo.

---

## Pendientes actuales

### 1. Saldo a favor y cuentas manuales para grupos (IMPLEMENTADO EN BASE DE DATOS Y CÓDIGO)

**Descripción:** Se permite crear cuentas de deuda o a favor de manera manual y asociarlas a un grupo, de modo que el saldo esté disponible para todos los huéspedes del grupo, no solo para la habitación que realizó el pago.

**Cambios realizados:**
- **Base de datos:** Se agregó la columna `grupo_id` (entero, nulo) a la tabla `hosteleria_cuentas` conForeignKey a `hosteleria_grupos(id)`. (`ALTER TABLE hosteleria_cuentas ADD COLUMN grupo_id INTEGER REFERENCES hosteleria_grupos(id) NULL;`)
- **Repositorio (`hosteleria_repository.dart`):** Se agregaron los métodos:
  - `crearCuentaGrupo(...)`: Crea una cuenta (deuda o favor) asociada directamente a un grupo, sin relación con una reserva específica.
  - `getResumenCuentaGrupo(grupoId)`: Retorna el total de deudas y saldos a favor pendientes de un grupo.
  - `listarCuentasGrupo(grupoId)`: Lista todas las cuentas del grupo para su visualización en la UI.

**Comportamiento:**
- Al crear una cuenta manual para el grupo, el usuario (recepción/leader) puede decidir si el saldo a favor estará disponible para **todo el grupo** (marcando la cuenta con `grupo_id`) o **solo para esa habitación** (sin `grupo_id`, comportamiento anterior).
- Al consumir saldo a favor, el sistema verificará tanto `huesped_id` como `grupo_id` para determinar de dónde proviene el saldo disponible.
- Las futuras estancias del mismo grupo podrán consumir estos saldos grupales.

**Pending UI work (por implementar):**
- Diálogo en el panel de grupos para "Añadir saldo a favor al grupo" / "Añadir cuenta pendiente al grupo".
- Pregunta en los pagos: "¿Asociar este saldo a favor al grupo?".
- Mostrar saldos grupales disponibles en el check-in/check-out de habitaciones del grupo.

**Próximos pasos:**
- Implementar la UI en `grupos_panel.dart` y `grupo_detalle_dialog.dart`.
- Integrar la pregunta en los flujos de pago y check-in.
- Probar el consumo de saldos grupales en estancias futuras.

---

## Pendientes actuales

Ninguno. Todas las migraciones documentadas se han aplicadas.
