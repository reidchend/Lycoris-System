# Pendientes de producción (DDL de PostgreSQL)

Este archivo lista los cambios de esquema de base de datos que deben aplicarse
manualemente en **PostgreSQL (producción)** con rol `postgres`, tal como lo
establece la política del proyecto:

> No ejecutar DDL/DML de producción sin autorización con rol `postgres`; > debug = SQLite local, release = PostgreSQL obligatorio sin fallback silencioso a SQLite.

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

### 1. Cruce de saldos/cuentas entre estancias consecutivas en la misma habitación (BUG reportado)

**Síntoma:** Cuando una misma habitación tiene dos estancias (check-in / check-out) el mismo día con **clientes distintos**, el saldo a favor de la segunda estancia aparece asociado al huésped de la primera estancia (ya finalizada) en el panel de **Cuentas**.

Ejemplo real:
- Estancia A: Daniel entra a la Habitación 35 el 27/12, paga exacto ($0 pendiente / $0 a favor), se retira mismo día.
- Estancia B: Kelvin entra a la misma Habitación 35 esa noche, deja saldo a favor de $50.
- Error: En el panel de Cuentas aparece **Daniel** con saldo a favor de $50 (el de Kelvin). La cuenta de Daniel debería permanecer en $0.

**Estado del código:** Se aplicó una corrección defensiva en `lib/features/hosteleria/data/hostel_cuentas_pagos.dart` (commit `28b4e4b`): al consumir saldo a favor (pago o renovación), el sistema prioriza el saldo de la misma reserva (estancia actual). Esto evita que se **use** el saldo equivocado al pagar, pero **no corrige** que Daniel aparezca con el saldo de Kelvin en el panel de Cuentas.

**Diagnóstico requerido (ejecutar en PostgreSQL de producción):**

La persona que resuelva esto debe ejecutar las 3 consultas siguientes en el orden indicado y usar los resultados para determinar la corrección exacta.

**Consulta 1: Ver si Daniel y Kelvin tienen el mismo ID de huésped o IDs diferentes**
```sql
SELECT id, nombre, apellido, numero_documento, cedula
FROM hosteleria_huespedes
WHERE nombre ILIKE 'daniel' OR nombre ILIKE 'kelvin'
ORDER BY id;
```
- Si tienen el **mismo `id`**, el sistema actualizó el registro de Daniel en lugar de crear uno nuevo para Kelvin al registrar el check-in de Kelvin.
- Si tienen **IDs diferentes**, continuar con la Consulta 2.

**Consulta 2: Ver las cuentas de favor pendientes y a qué huésped pertenecen**
```sql
SELECT c.id, c.huesped_id, c.reserva_id, c.tipo, c.descripcion,
       c.monto_pendiente, c.estado, c.creado_en,
       h.nombre AS huesped_nombre
FROM hosteleria_cuentas c
JOIN hosteleria_huespedes h ON h.id = c.huesped_id
WHERE c.tipo = 'favor' AND c.estado = 'pendiente'
ORDER BY c.id DESC;
```
- Anotar el `id` y `huesped_id` de la cuenta de favor de $50.
- Si la cuenta de $50 tiene `huesped_id = Daniel` (cuando debería ser de Kelvin), la cuenta se creó con el `huesped_id` equivocado.

**Consulta 3: Ver las reservas de la Habitación 35 y a qué huésped están vinculadas**
```sql
SELECT r.id, r.habitacion_id, r.huesped_id, r.estado, r.fecha_inicio, r.fecha_fin,
       h.nombre AS huesped_nombre, hab.numero AS habitacion_numero
FROM hosteleria_reservas r
JOIN hosteleria_huespedes h ON h.id = r.huesped_id
JOIN habitaciones hab ON hab.id = r.habitacion_id
WHERE hab.numero = '35'
ORDER BY r.fecha_inicio DESC;
```
- Verificar que la reserva de Estancia B (Kelvin) tenga `huesped_id` de Kelvin y no de Daniel.
- Verificar que la reserva de Estancia A (Daniel) esté en estado `finalizada`.

**Corrección según el escenario encontrado:**

- **Escenario A (mismo `huesped_id` para Daniel y Kelvin):** Corregir el flujo de UI en `lib/features/hosteleria/presentation/dialogs/checkin_reserva_dialog.dart` (función `_guardar`) para que, al crear un cliente nuevo desde el check-in, se cree un registro nuevo de huésped en lugar de actualizar uno existente.
- **Escenario B (IDs diferentes pero cuenta de favor con `huesped_id = Daniel`):** Ejecutar en PostgreSQL un `UPDATE` para reasignar la cuenta de favor al `huesped_id` de Kelvin, y revisar en `lib/features/hosteleria/data/hostel_cuentas_checkin.dart` y `lib/features/hosteleria/data/hosteleria_repository.dart` que al crear la cuenta de favor (sobrante de pago) se pase correctamente el `huesped_id` del titular de la estancia actual.
- **Escenario C (no hay cuenta mal asignada pero igual aparece en el panel):** El panel de Cuentas agrupa por `huesped_id` sin distinguir estancias. Considerar usar `resumenPorReserva(reservaId, huespedId)` en `lib/features/hosteleria/presentation/dialogs/cuentas_cliente_dialog.dart` cuando se abre desde una estancia específica.

**Verificación después de la corrección:**
```sql
-- Daniel NO debe tener saldo a favor pendiente
SELECT c.id, c.huesped_id, c.tipo, c.descripcion, c.monto_pendiente, c.estado,
       h.nombre AS huesped_nombre
FROM hosteleria_cuentas c
JOIN hosteleria_huespedes h ON h.id = c.huesped_id
WHERE c.tipo = 'favor' AND c.estado = 'pendiente'
  AND h.nombre ILIKE 'daniel';
-- Resultado esperado: 0 filas.

-- Kelvin SÍ debe tener su saldo a favor
SELECT c.id, c.huesped_id, c.tipo, c.descripcion, c.monto_pendiente, c.estado,
       h.nombre AS huesped_nombre
FROM hosteleria_cuentas c
JOIN hosteleria_huespedes h ON h.id = c.huesped_id
WHERE c.tipo = 'favor' AND c.estado = 'pendiente'
  AND h.nombre ILIKE 'kelvin';
```

**Archivos relevantes del código:**
| Archivo | Qué hace | Revisar si... |
|---------|----------|---------------|
| `lib/features/hosteleria/data/hostel_cuentas_pagos.dart` | Crea y consume saldos a favor | La cuenta de favor se creó con `huesped_id` equivocado |
| `lib/features/hosteleria/data/hostel_cuentas_checkin.dart` | Cargo de habitación al check-in | El `huespedId` pasado a `registrarCobroCheckIn` es incorrecto |
| `lib/features/hosteleria/data/hosteleria_repository.dart` | `crearEstancia`, `realizarCheckInCompleto`, `renovarEstancia` | El `titular.id` usado al crear cuentas |
| `lib/features/hosteleria/data/hostel_cuentas_queries.dart` | `resumenes`, `resumen`, `listar` | El panel agrupa mal por `huesped_id` |
| `lib/features/hosteleria/presentation/dialogs/cuentas_cliente_dialog.dart` | Panel de cuentas por cliente | No filtra por `reserva_id` cuando se abre desde una estancia |

**Pruebas automáticas:**
- `test/features/hosteleria/cuentas_reporte_usuario_test.dart` reproduce el escenario de clientes distintos y verifica que no haya mezclado de saldos.
- `test/features/hosteleria/cuentas_estancias_consecutivas_test.dart` cubre el caso de mismo titular en dos estancias.

Correr antes de commitear:
```
flutter test test/features/hosteleria/cuentas_reporte_usuario_test.dart
flutter test test/features/hosteleria/cuentas_estancias_consecutivas_test.dart
```

**Notas de seguridad:**
- No incluir `pubspec.lock` ni cambios ajenos en el commit.
- Hacer `git fetch origin` y `git pull --rebase origin main` antes de pushear si hay commits de otros desarrolladores.
- Staging solo de los archivos propios del arreglo.

---
Ninguno. Todas las migraciones documentadas se han aplicado.
