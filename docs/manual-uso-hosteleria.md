# Manual de uso · Lycoris Hostelería

Guía para empezar desde cero y usar el sistema de recepción de forma correcta.
Está escrita para quien nunca ha abierto la app: explica **qué es cada cosa**,
**para qué sirve** y **en qué orden hay que tocar las cosas**.

---

## 1. Qué es Lycoris Hostelería y qué maneja

Lycoris Hostelería es la app de recepción del hotel. Se conecta a la misma base
de datos de PostgreSQL que el resto del sistema (Inventario y POS), así que lo que
se cobra o se registra aquí se refleja en los libros, reportes y turnos.

Maneja cinco cosas principales:

| Concepto | Qué es |
|---|---|
| **Habitaciones** | El inventario de habitaciones del hotel, con su tipo, capacidad, piso y estado (libre, ocupada, reservada, aseo, mantenimiento). |
| **Reservas y estancias** | Una *reserva* es un compromiso futuro (todavía no entra el cliente). Una *estancia* es la ocupación real: empieza con **check-in** y termina con **check-out**. |
| **Cuentas** | El libro de cada cliente: deudas (lo que debe) y saldos a favor (dinero que se le quedó a favor por un pago de más o un anticipo). |
| **Grupos** | Empresas, congresos o grupos de huéspedes que se agrupan para verlos juntos y cobrarlos en conjunto. |
| **Turnos** | La sesión de trabajo del recepcionista: quién abrió la caja, cuánto se cobró y el corte al cerrar. |

### Conceptos que conviene conocer antes de empezar

- **Reservada vs. Ocupada**: `Reservada` es una promesa para el futuro; `Ocupada`
  significa que el cliente ya hizo check-in y está en la habitación.
- **Modalidad Por noche / Por horas (OP)**: en *Por noche* la salida operativa es
  siempre a las **12:00 del día siguiente**; en *Por horas (OP)* se cobra por un
  bloque de horas con una hora límite. En la tarjeta aparece `OP · X min` y si se
  pasa del límite marca `OP vencida`.
- **Entrada anticipada**: si el cliente llega entre **06:00 y 12:00**, el sistema
  ofrece aceptar entrada anticipada (salida al día siguiente a las 12:00) y cobrar
  un cargo por eso, salvo que se marque la excepción «no cobrar el cargo».
- **Salida operativa 12:00**: todas las estancias por noche anclan la salida al
  mediodía. Si llega antes de las 06:00, la salida es el mismo día a las 12:00.
- **Deuda / Saldo a favor**: si un cliente paga de más, o cancela algo ya cobrado,
  queda un **saldo a favor** (`favor`) que se puede usar para pagar otras deudas
  o devolver en efectivo («Entregar saldo»). Una **deuda** (`deuda`) es un cargo
  pendiente. El saldo del cliente es `deudas − saldos a favor`.
- **Colchón adicional**: opción en el check-in que suma **$10** al costo.
- **Tasa de cambio**: los libros se llevan en **dólares (USD)**. Para cobrar en
  bolívares (Bs) hay que tener configurada la tasa `Bs por $1`, compartida con POS.
- **Primera toma del sistema**: carga inicial para pasar el estado actual del hotel
  (qué habitaciones están ocupadas, quién está dentro y con cuánto saldo) desde un
  proceso en papel o sistema anterior. Solo se hace **una vez**, al arrancar.
- **Admin vs. recepcionista**: el usuario administrador ve además *Configuración* y
  *Primera toma del sistema*; el recepcionista trabaja con habitaciones, cuentas,
  grupos y turnos.

---

## 2. Entrar al sistema (paso a paso)

### 2.1 Configurar la conexión (solo la primera vez)

1. Abra **Lycoris Hostelería**.
2. Si aparece la pantalla de conexión o no carga el personal, toque el ícono de
   ajustes de red **«Configurar conexión»** arriba a la derecha.
3. Ingrese host, puerto, base (`control_entradas`), usuario y contraseña/token del
   proxy. En Windows y Android se guarda en el dispositivo; en web el navegador
   usa el proxy automáticamente.
4. Si no hay red o el servidor no responde, aparece un banner con **«Reintentar»**:
   espere o pruebe de nuevo.

> Si ve un banner ámbar **«MODO PRUEBAS · Base de datos SQLite local»**, está
> usando una base local de prueba y **no** toca la base real de producción.

### 2.2 Elegir recepcionista e iniciar sesión

1. En la pantalla de inicio verá dos pestañas: **Personal** y **Turnos**.
2. En **Personal**, toque la tarjeta del recepcionista o el botón
   **«Iniciar sesión como …»**. Solo aparecen usuarios con acceso al módulo
   *Hostelería*; si no hay ninguno, pida a un administrador que asigne el módulo
   en *Configuración → Usuarios*.
3. Si ese usuario tiene PIN, se abre **«PIN de <nombre>»**: escriba los 4 dígitos
   y toque **«Entrar»**. Si está mal aparece «PIN incorrecto» y puede reintentar.
4. Al entrar ocurre una de tres cosas:
   - **Ya hay un turno abierto**: se une automáticamente a ese turno (el texto
     dice «Se unirá al turno abierto por <nombre>»).
   - **No hay turno abierto**: se abre un turno nuevo y usted queda como
     *aperturista* (quien podrá cerrarlo al final del día).
   - **Usuario desarrollador o base sin tablas de turnos**: entra sin turno;
     puede trabajar igual, pero no verá corte de caja.

### 2.3 Pestaña Turnos (antes de entrar)

En **Turnos** puede ver el turno abierto (con quién lo abrió, participantes en
línea, cantidad de cobros y total) y los **últimos 30 turnos cerrados**.
- **«Unirse al turno»** o **«Ir a Personal»** lleva a la pestaña Personal para
  entrar con su nombre.
- Tocar un turno cerrado abre el detalle: apertura/cierre, caja inicial, total
  cobrado, caja final, participantes y el reporte copiable.

> Nota: el envío automático de reportes por WhatsApp está desactivado por ahora;
> el reporte se puede **copiar** desde el diálogo.

---

## 3. Recorrido por la pantalla principal

Al entrar se ve **Hostelería**, con el subtítulo `Recepción · <operador> · Turno #<id>`.

### Barra superior (arriba a la derecha)

| Botón | Qué hace |
|---|---|
| **Sincronizar** (ícono de recarga) | Recarga habitaciones, reservas, cuentas y turno desde la base de datos. Úselo si otro compañero hizo un cobro o un check-in. |
| **Tema claro/oscuro** | Cambia la apariencia de la app. |
| **Salir / cambiar usuario** | Sale del turno (no lo cierra) y vuelve al login para que entre otra persona. |
| **Configuración** (engranaje, solo admin) | Abre las 5 pestañas de configuración. |
| **Primera toma del sistema** (solo admin) | Abre la carga inicial del hotel. |
| **Cerrar turno** (solo aperturista) | Genera el corte de caja y cierra el turno. |

### Isla de navegación (arriba, centro)

Tocando la isla se despliega un menú con las tres secciones y el acceso a **Mi turno**:

1. **Habitaciones** — el grid y la agenda del hotel (lo más usado).
2. **Cuentas** — libro de deudas y saldos a favor de los clientes.
3. **Grupos** — empresas/eventos con sus habitaciones y cobros conjuntos.
4. **Mi turno** — libro de ingresos, reportes y detalle de los cobros del turno.

Si la app detecta que el turno fue cerrado desde otra terminal, muestra un aviso
y devuelve al login automáticamente.

### Flujo diario recomendado (resumen)

```mermaid
flowchart TD
    A[Entrar: elegir recepcionista + PIN] --> B{¿Hay turno abierto?}
    B -- Sí --> C[Unirse al turno]
    B -- No --> D[Abrir turno nuevo · usted es aperturista]
    C --> E[Revisar grid Actual + barra de resumen]
    D --> E
    E --> F[Reservar / Check-in]
    F --> G[Operación diaria: cobrar, cargos, renovar, mover]
    G --> H[Check-out del cliente]
    H --> I[Habitación pasa a Aseo]
    I --> J[Marcar limpia → Disponible]
    G --> K[Mi turno: libro, reportes, cobros]
    K --> L{¿Es aperturista?}
    L -- Sí --> M[Cerrar turno + corte de caja + libro INMV]
    L -- No --> N[Salir / cambiar usuario]
```

---

## 4. Sección Habitaciones

### 4.1 Elegir vista: Actual / Semana / Mes

Arriba a la izquierda hay un selector de tres opciones:

- **Actual**: el **grid de tarjetas** con el estado de hoy. Es la vista de trabajo
  diaria.
- **Semana / Mes**: una **línea de tiempo** con filas por habitación y barras por
  reserva. Se navega con las flechas «anterior / siguiente / Hoy». Tocar una
  barra abre el detalle de esa habitación.

### 4.2 Leer la barra de resumen

Encima del grid aparecen chips con el conteo del hotel: **Total**, **Ocupadas**
(incluye OP), **Aseo**, **Mantenimiento**, **Libres**, **Vendidas para hoy**,
**Reservas activas sin check-in**, **Cuentas pendientes** y **Saldo a favor**.
Los dos últimos son **clicables** y llevan directo a la sección *Cuentas*.

### 4.3 Leer una tarjeta de habitación

Cada tarjeta muestra:

- **Número** y **nombre del huésped** (o la capacidad/estado si está libre).
- **Piso y tipo** de habitación.
- **Color del fondo y borde** según el estado:
  - Verde: Ocupada (o azul claro: OP por horas).
  - Naranja: Reservada.
  - Amarillo/deuda: el cliente tiene deuda pendiente.
  - Rojo: estadía vencida o salida hoy.
  - Morado: Aseo. Gris: Mantenimiento. Acento: Disponible.
- **Indicadores**: monto de deuda, saldo a favor, «Reserva paga» (verde),
  «Estadía vencida», «Sale hoy», «Colchón adicional», `OP · X min` / «OP vencida»,
  ícono de restaurante si hay comanda POS abierta, franja con el **color y nombre
  del grupo** si pertenece a uno.
- **Menú de 3 puntos**: «Marcar limpia», «Aseo», «Mantenimiento».

#### Ciclo de estados de una habitación

```mermaid
stateDiagram-v2
    [*] --> Disponible: Marcar limpia / alta
    Disponible --> Reservada: Reservar (no ocupa hoy)
    Disponible --> Ocupada: Check-in directo
    Reservada --> Ocupada: Check-in desde reserva
    Reservada --> Cancelada: Cancelar reserva
    Ocupada --> Ocupada: Renovar estancia
    Ocupada --> Aseo: Check-out
    Ocupada --> Reservada: Anular check-in (sin cancelar reserva)
    Ocupada --> Cancelada: Anular check-in + cancelar reserva
    Aseo --> Disponible: Marcar limpia
    Disponible --> Aseo: Enviar a aseo
    Disponible --> Mantenimiento: Poner en mantenimiento
    Mantenimiento --> Disponible: Marcar limpia
    Cancelada --> [*]
```

> **Reservada** y **Ocupada** se consideran activas y bloquean la habitación.
> **Aseo** y **Mantenimiento** bloquean para reservas nuevas hasta «Marcar limpia».
> La tarjeta además cambia de color si hay **deuda**, **estadía vencida** o **OP vencida**.

### 4.4 Acciones rápidas desde la tarjeta

| Acción | Cómo se hace | Qué hace |
|---|---|---|
| **Abrir detalle** | Tocar la tarjeta | Abre el detalle de la habitación/reserva (ver §6). Si está libre, abre directamente el check-in. |
| **Cambiar estado de limpieza** | Menú de 3 puntos → limpia / aseo / mantenimiento | Cambia el estado operativo de la habitación. No modifica reservas. |
| **Ver activos de la habitación** | **Clic derecho** (o mantener presionado) | Muestra los activos registrados en Inventario con ubicación `hab<número>`. Solo lectura. |
| **Mover una reserva** | **Arrastrar** la tarjeta hasta otra habitación vacía (en móvil, pulsación larga) | Cambia la reserva de habitación. Solo se permite si el destino está libre y operativo, y no hay solape de fechas. |

---

## 5. Crear una reserva y hacer check-in

```mermaid
flowchart TD
    A[Tocar habitación libre o «Reservar»] --> B{¿Modo?}
    B -- Reserva --> C[Elegir tipo + datos titular + fechas]
    C --> C2{¿Dejar reserva paga?}
    C2 -- Sí --> C3[Agregar anticipo multimétodo]
    C2 -- No --> C4[Guardar → Reservada]
    C3 --> C4
    B -- Check-in --> D[¿Reservas futuras en la habitación?]
    D -- Sí --> D2[Aviso de reserva futura → OK]
    D -- No --> E[Paso 1: buscar/registrar cliente + estancia]
    D2 --> E
    E --> E2[Guardar datos cliente → Siguiente]
    E2 --> F[Paso 2: resumen + deudas anteriores + cobros]
    F --> F2{¿Hay cobro o saldo a favor?}
    F2 -- Sí --> F3[Finalizar → registra pago en el turno]
    F2 -- No --> F4[Finalizar → deuda pendiente]
    F3 --> G[Habitación Ocupada]
    F4 --> G
    C4 -. Llega el cliente .-> H[Check-in desde reserva → Paso 2]
    H --> G
```

### 5.1 Crear una reserva (sin ocupar todavía)

Se usa cuando alguien reserva para el futuro o para hoy pero **todavía no llega**.

1. En *Habitaciones*, toque **«Reservar»** (arriba a la derecha).
2. Elija el **tipo de habitación** deseado (el sistema ya excluye las ocupadas).
3. En el formulario «Nueva reserva» complete:
   - **Datos del titular**: tipo y número de documento → **Buscar**. Si el
     cliente ya existe, carga sus datos; si no, aparece «Cliente nuevo…» y lo
     registra al guardar.
   - **Acompañantes** y **vehículos** (opcional), respetando la capacidad.
   - **Habitación**, **modalidad** (Por noche / Por horas OP), **fecha de entrada**
     y **salida** (o bloque de horas).
   - **Grupo** opcional (o «Nuevo grupo»).
   - **Colchón adicional** (+$10) si aplica.
   - **«Dejar reserva paga»** si quiere cobrar un anticipo o la totalidad ahora:
     marque la casilla, elija métodos (y tasa si es en Bs) y monto. El cobro entra
     a la caja del turno actual y se descuenta al hacer el check-in.
4. Toque **«Reservar»**. Si no hay habitaciones del tipo libre aparece un aviso;
   elija otro tipo o fecha.

> Al crear una reserva se envía un aviso por WhatsApp al grupo de Hostelería sin
> bloquear la app (si el bot está configurado).

### 5.2 Hacer check-in directo (cliente que llega sin reserva)

Se abre tocando una habitación **libre** → **«Check-in directo»** (o tocando la
tarjeta directamente). Son **2 pasos**:

#### Paso 1 de 2 · Datos del cliente y la estancia

1. **Identificación**: tipo + número de documento → **Buscar**. Si no existe,
   se registra como cliente nuevo. *No puede avanzar sin guardar los datos del
   cliente* («Primero guarde los datos del cliente»).
2. **Titular**: complete nombre, teléfono, correo, etc. en `HuespedForm`.
3. **Acompañantes**: «Agregar» → buscar por documento o registrar nuevo. El
   contador `personas/capacidad` impide superar el máximo de la habitación.
   Se pueden editar o quitar.
4. **Vehículos**: «Agregar vehículo» → **placa** (obligatoria) y modelo opcional.
5. **Colchón adicional**: marque si solicita (+$10).
6. **Estadía**:
   - **Por noche**: fecha/hora de entrada, fecha de salida (12:00) y selector de
     noches `+/-`.
   - **Por horas (OP)**: fecha/hora de entrada y bloque de horas.
   - **Grupo**: opcional, selector o «Nuevo grupo».
7. **Entrada anticipada** (solo noche, llegada entre 06:00 y 12:00): switch
   «Aceptar entrada anticipada» (activo por defecto) y «Excepción: no cobrar el
   cargo» si se decide no cobrarla.
8. Toque **«Guardar datos cliente»** y luego **«Siguiente»**.

> Si la habitación tiene reservas futuras, antes de continuar aparece un aviso
> **«Aviso de reserva futura»** con las fechas y el huésped; toque **«OK»**.

#### Paso 2 de 2 · Pago

1. Vea el resumen: habitación, costo de estancia, colchón, «Ya pagado en reserva»
   y **«Total a pagar ahora»**.
2. Si hay **estancias anteriores del mismo cliente con deuda**, puede marcarlas
   para cobrarlas en el mismo acto; también puede usar un **saldo a favor**.
3. En el panel derecho, **«¿Cómo paga el cliente?»**:
   - Toque un **método** (Efectivo $, Zelle, Binance, Efectivo Bs, Pago Móvil Bs,
     Punto de Venta Bs, Transferencia Bs).
   - Escriba el **monto recibido**. Si el método es en Bs puede alternar entre
     `Bs` y `$`; para convertir necesita la tasa configurada.
   - Complete los datos exigidos por el método (referencia, teléfono, titular,
     banco, últimos 4 dígitos, correo o cédula según corresponda).
   - Toque **«Agregar cobro»**. Repita para pagar con varios métodos.
   - Si la tasa no está puesta, toque **«Configurar/Cambiar»** en el banner de tasa,
     escriba los bolívares por 1 dólar (o **«Consultar BCV»**) y **«Guardar tasa»**.
4. Revise totales, restante o sobra. El sobrante queda como **saldo a favor**.
5. Toque **«Finalizar»**. Si no agregó ningún cobro, la estancia queda con la
   deuda pendiente (no se bloquea el check-in).

### 5.3 Hacer check-in desde una reserva existente

Abra la habitación (o la barra en Semana/Mes) → **«Check-in»**. El titular y las
fechas ya vienen cargados; solo revise datos, acompañantes/vehículos y pase al
**Paso 2 (pago)**. Si la reserva ya estaba **paga**, el sistema muestra
«Reserva paga» y solo debe cobrar extras (entrada anticipada, colchón, deudas
anteriores): agregar un cobro de habitación de nuevo está bloqueado para no duplicar.

### 5.4 Abonar una reserva antes del check-in

En el detalle de una habitación **Reservada**, toque **«Cobrar / abonar ahora»**
(o **«Agregar abono»** si ya estaba paga; abre `AbonarReservaDialog`): ve «Reserva
paga / abonado / pendiente», registra un pago completo o parcial con el mismo
formulario multimétodo y aparece el mensaje «Pago de reserva registrado en el
turno actual».

---

## 6. Detalle de la habitación (todo lo que se puede hacer)

Al tocar una tarjeta se abre el detalle, que cambia según el estado:

### 6.1 Habitación libre (sin reserva)
Botones: **Reservar**, **Check-in directo**, **Aseo**, **Mantenimiento**, **Cerrar**.

### 6.2 Habitación en Aseo o Mantenimiento
Botón principal: **«Marcar limpia»** → vuelve a *Disponible*. **Cerrar**.

### 6.3 Reserva `Reservada` (pendiente de llegada)
- **«Check-in»** → flujo §5.3.
- **«Cancelar reserva»** → pide confirmación. La reserva queda cancelada y se
  cierran los cargos pendientes de esa reserva; **los pagos/anticipos ya cobrados
  quedan en el historial y no se devuelven automáticamente** (pueden usarse como
  saldo a favor o entregarse desde *Cuentas*).
- **«Cobrar / abonar ahora»** si aplica, y **«Asignar a grupo»** tocando el grupo
  en el encabezado.

### 6.4 Reserva `Ocupada` (cliente dentro)
- **«Check-out»** → confirmación «Confirmar check-out»: marca la reserva como
  *finalizada*, guarda la hora real de salida y deja la habitación en **Aseo**.
  Antes de confirmar, revise que no queden deudas sin cobrar (o cúbrelas desde
  «Pagar deudas»).
- **«Renovar»** (solo modalidad *Por noche*): abre «Renovar Hab. X»:
  1. Indique las **noches a agregar** (`+/-`); ve la salida actual y la nueva.
  2. Ve el **total** (`costo noche × noches`).
  3. Switch **«Cobrar ahora»** (activo por defecto): si está activo registra el
     cobro en efectivo; si lo apaga, deja el monto como deuda pendiente.
  4. Al confirmar, si «Cobrar ahora» y hay deuda, se abre el modal de pago. Si no
     se concreta el pago, la renovación se **revierte** («Renovación cancelada: no
     se registró el pago»).
- **«Anular check-in»**: para deshacer un check-in por error.
  - Si venía de reserva: puede elegir «Cancelar también la reserva» (si no, vuelve
    a `Reservada`).
  - Si fue check-in directo: se cancela la estancia.
  - Revierte los cobros del check-in y **conserva anticipos previos**. No se puede
    anular si el cobro ya se usó para otros cargos o si el saldo a favor ya fue
    consumido.
- **«Observación»**: campo (máx. 240 caracteres) + **«Guardar observación»**;
  luego se puede **«Editar»**.
- **«Cuenta de la estancia»** (panel lateral): cargos, saldos y pagos de esa
  estancia (ver §7).
- **Personas y vehículos**: `PersonasEstanciaCard` con «Agregar acompañante» y
  «Agregar vehículo» (bloquea si la capacidad está completa).
- **Ficha del titular**: botón «Ver» → ficha de solo lectura → «Editar datos».

---

## 7. Cuentas: deudas, saldos a favor y cobros

### 7.1 Cómo se organizan

Cada movimiento en el libro (`hosteleria_cuentas`) es un **asiento**:
- **Deuda**: un cargo (costo de habitación, lavandería, minibar, entrada
  anticipada, etc.).
- **Saldo a favor**: un crédito (cobro de más, anticipo no usado, devolución).
- Puede ser **de sistema** (generado por check-in, renovación, POS) o **manual**
  (agregado por el recepcionista).
- Cada asiento tiene un **saldo pendiente**; cuando se paga pasa a `pagada`.

El saldo del cliente es `suma(deudas pendientes) − suma(saldos a favor pendientes)`.

### 7.2 Ver el libro de un cliente

1. Abra la sección **Cuentas** desde la isla de navegación (o toque el chip
   «Cuentas pendientes» del resumen del grid).
2. Busque por **nombre o documento** (o deje vacío para ver todos).
3. Toque la tarjeta del cliente → «Cuenta de <nombre>»:
   - Totales: **Deuda pendiente**, **A favor**, **Saldo a pagar / Saldo a favor**.
   - **Movimientos**: cada cargo/saldo con botones de corrección.
   - **Pagos realizados**: expandibles para ver a qué deuda se aplicó cada cobro.

### 7.3 Agregar un cargo o saldo a favor manualmente

1. En *Cuentas* → **«Nueva cuenta»**, o desde el detalle del cliente / estancia →
   **«Agregar cargo»** o **«Agregar saldo a favor»**.
2. Si no viene fijo el cliente: escriba el **documento** y toque **Buscar**.
   («No hay cliente con ese documento. Regístrelo en el check-in»).
3. Elija **Tipo**: `Deuda` o `Saldo a favor`.
4. Escriba el **Monto** (> 0) y una **Descripción** (ej. «Lavandería»; si la deja
   vacía se usa «Cargo manual» o «Saldo a favor»).
5. Si es **Deuda**, elija cómo cobrarlo:
   - **Dejar pendiente**: se suma a la deuda del cliente.
   - **Cobrar ahora**: al guardar se abre el modal de pago.
   - **Usar saldo a favor**: descuenta el cargo del favor disponible (deshabilitado
     si el cliente no tiene saldo a favor).
6. Toque **«Guardar»**.

### 7.4 Cobrar deudas (modal «Pagar deudas» / «Pagar cuentas»)

Se abre desde «Pagar deudas» en el detalle del cliente o de la estancia.

```mermaid
flowchart LR
    A[Seleccionar deudas] --> B[Opcional: usar saldo a favor]
    B --> C[Agregar cobros por método]
    C --> C1{¿Método en Bs?}
    C1 -- Sí --> C2[Verificar tasa BCV → Guardar tasa]
    C1 -- No --> D[Resumen: total / restante / sobra]
    C2 --> D
    D --> E[Confirmar pago]
    E --> F[Aplicar a deudas + registrar en el turno]
    F --> G{¿Sobrante?}
    G -- Sí --> H[Generar saldo a favor del cliente]
    G -- No --> I[Deudas saldadas]
```

**Columna izquierda — qué se paga**
1. Marque con el checkbox las **deudas** que va a saldar (puede ser una o varias).
   Vea «Total seleccionado».
2. Si el cliente tiene saldo a favor, marque **«Usar saldo a favor»** (se aplica
   después de los cobros, no descuenta automáticamente).
3. Agregue los **cobros** con el panel derecho (puede combinar métodos).
4. En el **resumen** verifique: Total a cubrir, Saldo a favor aplicado, Cobros
   agregados y **Restante / Sobra**. Si falta dinero puede agregar otro cobro; si
   sobra, el excedente queda como saldo a favor del cliente.
5. Toque **«Confirmar pago»** (se habilita cuando hay un cobro o se usa saldo a
   favor). Mensaje final: «Deudas seleccionadas saldadas correctamente»,
   «Pago incompleto. Quedan … pendientes» o «Pago registrado. Quedó … a favor».

**Columna derecha — cómo paga (`PagoMultiForm`)**
1. Toque un **método de pago**:
   - **Efectivo $**, **Zelle** (referencia + correo), **Binance** (referencia),
     **Efectivo Bs**, **Pago Móvil Bs** (referencia, teléfono, cédula, banco
     opcional), **Punto de Venta Bs**, **Transferencia Bs** (referencia, titular,
     banco opcional).
2. Escriba el **monto recibido**; en métodos Bs puede alternar `Bs / $`.
3. Complete los campos obligatorios que aparecen.
4. **«Agregar cobro»**. Repita si paga con más de un método.
5. Si el método es en Bs y no hay tasa: toque **«Configurar/Cambiar»**, escriba
   los **bolívares por 1 dólar** o **«Consultar BCV»**, y **«Guardar tasa»**.

### 7.5 Entregar saldo a favor (devolución en efectivo)

Cuando el cliente tiene saldo a favor y quiere que se lo devuelva: en «Cuenta de
<nombre>» toque **«Entregar saldo»**, indique el monto (≤ disponible) y confirme.
Se registra una devolución (`DEVOLUCION-*`) que descuenta el favor.

### 7.6 Corregir un cargo por error

- Si el asiento es **manual** y está pendiente sin pagos aplicados: **«Eliminar»**
  (confirma y borra el asiento).
- Si es **de sistema** y está pendiente sin pagos aplicados: **«Dar de baja»**
  (confirma, se marca pagado con monto 0 y queda en historial).
- Los **pagos ya aplicados** no se eliminan desde estas pantallas: para corregir
  un cobro, registre un saldo a favor o una devolución.

---

## 8. Grupos (empresas, congresos, eventos)

### 8.1 Crear un grupo

1. Sección **Grupos** → **«Nuevo grupo»**.
2. Complete **«Nombre o empresa»** (obligatorio), **Notas** (opcional) y elija un
   **Color** (abre el selector de color; el color identifica al grupo en el grid).
3. **«Guardar»**. Se abre el detalle del grupo.

### 8.2 Asignar habitaciones a un grupo

Desde el detalle de una habitación/reserva, toque el grupo en el encabezado
(«Sin grupo (tocar para asignar)») → elija el grupo o **«Crear grupo nuevo»** →
**«Guardar»**. Las habitaciones del grupo se ven con la franja de su color en el
grid y aparecen en el detalle del grupo.

### 8.3 Nombrar líder del grupo

En el detalle del grupo, cada estancia tiene una **estrella**: toque la de la
habitación del líder («Nombrar líder del grupo»). Solo puede ser líder un huésped
con estancia activa en el grupo. Si no hay líder, el detalle indica «Sin líder
asignado · toque la estrella de una habitación».

### 8.4 Cobrar un grupo

1. En el detalle del grupo → **«Cobrar grupo»** (o desde una estancia del grupo →
   «Pagar cuentas del grupo» → **«Todas las habitaciones del grupo»**).
2. Vea la lista «Hab. X · Cliente · descripción» con el pendiente de cada
   habitación. Marque/desmarque todas o las que correspondan y vea el total.
3. Agregue los cobros con el mismo `PagoMultiForm` (métodos, montos, tasa BCV si
   aplica) → **«Confirmar cobro»**.
4. El sistema reparte el dinero entre las deudas seleccionadas en orden y deja el
   sobrante como **saldo a favor del huésped de la primera deuda**. Las cuentas
   siguen siendo individuales por huésped; el grupo solo agrupa para consulta y
   cobro conjunto.

### 8.5 Editar o archivar

En el detalle del grupo: **«Editar»** (nombre, notas, color) y **«Archivar»**
(pide confirmación: el grupo se desactiva y las habitaciones quedan visibles y
cobrables individualmente, pero fuera del grupo).

---

## 9. Turnos, «Mi turno» y libros

### 9.1 «Mi turno» (isla de navegación)

Abre `HostelTurnoResumenScreen` con dos bloques:

1. **Libro de ingreso de clientes**:
   - **«Ver hoy»**: abre *Huéspedes Diarios* del día actual.
   - **«Elegir rango»**: abre el reporte para elegir semana, mes, año o rango
     personalizado.
   - **«Libro INMV»**: abre el *Libro de Huéspedes* (formato INMV) de hoy.
2. **Historial del turno**: desde la apertura hasta ahora (o hasta el cierre),
   tabla de habitaciones vendidas/ocupadas en el turno: habitación, tipo,
   huésped, modalidad, estado, entrada, salida, cobrado en el turno, método de
   pago y pendiente. El botón **«Ver»** abre el detalle de cobros (hora, método,
   monto, referencia) y totales.

### 9.2 Reporte «Huéspedes Diarios»

Accesible desde *Mi turno*. Muestra KPIs (Total, Ocupadas, Reservadas,
Anticipadas, Cobrado) y el detalle por habitación (huésped, check-in, salida
12:00, entrega real, entrada anticipada, documento, teléfono, nacimiento, tipo,
modalidad, acompañantes, vehículos, grupo).
- Menú de **rango**: Esta semana / Este mes / Este año / Personalizado.
- **Exportar Excel** e **Imprimir / Guardar PDF**.

### 9.3 Libro de Huéspedes (INMV)

Muestra el texto del libro para una fecha (por defecto hoy), con opción de
cambiar fecha, refrescar y **«Enviar al WhatsApp»** (si está configurado).
También se genera al cerrar el turno si se marca esa opción.

### 9.4 Cerrar el turno (solo quien lo abrió)

1. En la barra superior toque **«Cerrar turno»** (visible solo si es aperturista
   y hay turno abierto).
2. Revise el diálogo «Cierre de turno · Hostelería»: caja inicial, total cobrado,
   caja final, participantes, quién aperturó y duración.
3. Si quiere incluir el libro INMV del rango del turno, marque
   **«Enviar libro de huéspedes (INMV)»**.
4. Toque **«Confirmar cierre»**. Se guarda el corte (`hosteleria_cierres`), se
   cierra la sesión y se muestra el **reporte generado** con botón «Copiar».
5. Si hay más recepcionistas trabajando, se les avisará en su próxima pantalla
   que el turno fue cerrado y volverán al login.

```mermaid
sequenceDiagram
    participant A as Aperturista
    participant S as Sistema
    participant O as Otros recepcionistas
    A->>S: Tocar «Cerrar turno»
    S-->>A: Diálogo con caja inicial / cobrado / caja final
    A->>S: Confirmar cierre (± libro INMV)
    S->>S: Guardar corte en hosteleria_cierres
    S-->>A: Reporte generado (copiable)
    S-->>O: Aviso «turno cerrado en otra terminal»
    O->>S: Vuelve al login
```

---

## 10. Configuración (solo administrador)

Botón **Configuración** en la barra superior. Tiene 5 pestañas:

| Pestaña | Qué se hace |
|---|---|
| **Habitaciones** | Alta/edición de habitaciones y tipos (compartida con POS): número, piso, tipo, capacidad. |
| **Usuarios** | Directorio central: crear/editar usuarios, asignar el módulo *Hostelería* y activarlos. Sin esto nadie aparece en el login. |
| **Tarifas** | Costo por tipo de habitación: **Noche**, **Por horas (OP)** y **Entrada anticipada**. Botón de editar por tipo. Texto: «El costo se agrega como deuda pendiente al hacer check-in». |
| **Métodos de pago** | Lista informativa de métodos activos, moneda (USD/Bs) y datos que exige cada uno. La tasa USD→Bs se administra desde el modal de pago. |
| **Sistema** | Actualizaciones, «Configurar conexión» de base de datos y switch de tema claro/oscuro. |

---

## 11. Primera toma del sistema (solo administrador, una sola vez)

Se usa **al poner en marcha el hotel**, para cargar el estado actual sin tener que
hacer check-in a cada cliente que ya está alojado.

1. En la barra superior toque **«Primera toma del sistema»** (solo admin; si
   entra otro usuario ve «Acceso restringido» y «Cambiar de usuario»).
2. Vea la lista por habitación (`getAperturaInicial`). Filtre por estado o busque
   por número/tipo.
3. En cada fila:
   - Cambie el **estado operativo** (libre / aseo / mantenimiento / ocupada).
   - Si marca **ocupada**, complete **nombre del huésped (referencia)**,
     **fecha de entrada** y **fecha de salida**, y elija el **saldo**
     (`ninguno` / `deuda` / `a favor`) con su monto.
   - Al pasar a no ocupada se limpian referencia, saldo y fechas; al pasar a
     ocupada la fecha de entrada se autocompleta con hoy.
4. Toque **«Guardar»** en la barra inferior. Validaciones:
   - Habitación ocupada sin nombre de referencia → error.
   - Ocupada sin fecha de entrada → error.
   - Salida anterior a la entrada → error.
   - Saldo distinto de «ninguno» con monto ≤ 0 → error.
5. Al guardar se crean/actualizan los huéspedes de referencia, las reservas
   ocupadas y los saldos en el libro, y se refresca el grid.

> No vuelva a ejecutar la primera toma después de empezar a operar: sobrescribiría
> el estado en curso.

---

## 12. Solución de problemas y mensajes frecuentes

| Mensaje | Qué significa / qué hacer |
|---|---|
| **«Base de datos no disponible»** | No hay conexión configurada o el servidor no responde. Revise *Configurar conexión* o toque «Reintentar» en el banner. |
| **«MODO PRUEBAS · Base de datos SQLite local»** | Está en base local de prueba; los datos no van a producción. |
| **«PIN incorrecto»** | El PIN de 4 dígitos no coincide; reintente o pida al admin que lo reestablezca. |
| **«No hay recepcionistas con acceso»** | Ningún usuario tiene el módulo *Hostelería*: asígnelo en *Configuración → Usuarios*. |
| **«No hay habitaciones disponibles para reservar»** | Todas están ocupadas o en aseo/mantenimiento; elija otra fecha o libere una. |
| **«La habitación permite N persona(s) como máximo»** | Quite acompañantes o elija una habitación de mayor capacidad. |
| **«Primero guarde los datos del cliente»** | Busque/registre el titular antes de pasar al paso 2 del check-in. |
| **«Configure la tasa de cambio para cobrar en Bs»** | Abra el banner de tasa en el modal de pago, ponga la tasa o consulte BCV y guarde. |
| **«Seleccione al menos una deuda» / «Agregue un cobro o use saldo a favor»** | Marque las deudas y agregue un cobro o active el saldo a favor antes de confirmar. |
| **«Renovación cancelada: no se registró el pago»** | No se completó el cobro de la renovación; se revirtió el cambio de fechas. |
| **«No se pudo mover la reserva…»** | El destino no está libre/operativo o hay solape de fechas. |
| **«El turno fue cerrado en otra terminal»** | Otra persona cerró el turno: vuelva a entrar por *Personal* o *Turnos*. |

---

## 13. Cómo ilustrar el manual con capturas reales

Los diagramas de este documento están en **Mermaid** y se ven directamente en
GitHub. Para agregar capturas de la app real:

### 13.1 Tomar las capturas

En Linux (Wayland requiere `GDK_BACKEND=x11`):

```bash
cd control-entradas-salidas
GDK_BACKEND=x11 flutter run -d linux -t lib/main_hosteleria.dart
```

Luego capture la ventana con `gnome-screenshot -w`, `scrot -u` o
`import -window root`. En Windows use **Recortes** (`Win + Mayús + S`) o
`Snipping Tool`; sobre la imagen puede dibujar flechas y cuadros con
**Excalidraw** o **Draw.io** (exporte como PNG).

### 13.2 Dónde guardarlas y cómo enlazarlas

Guarde los PNG en `docs/images/` (cree la carpeta si no existe) y enlácelos desde
la sección correspondiente:

```markdown
![Grid de habitaciones](images/01-grid-habitaciones.png)
```

### 13.3 Lista de capturas recomendadas

| # | Archivo sugerido | Pantalla que muestra | Sección |
|---|---|---|---|
| 1 | `01-login-personal.png` | Login → pestaña Personal (elegir recepcionista) | §2.2 |
| 2 | `02-login-turnos.png` | Pestaña Turnos (turno abierto / cerrados) | §2.3 |
| 3 | `03-grid-actual.png` | Grid, barra de resumen e isla de navegación | §4 |
| 4 | `04-tarjeta-estados.png` | Tarjetas con ocupada, reservada, deuda, OP, grupo | §4.3 |
| 5 | `05-detalle-ocupada.png` | Detalle de habitación ocupada (botones y cuentas) | §6.4 |
| 6 | `06-reserva-nueva.png` | Formulario «Nueva reserva» + «Dejar reserva paga» | §5.1 |
| 7 | `07-checkin-paso1.png` | Check-in paso 1 (cliente, estancia, acompañantes) | §5.2 |
| 8 | `08-checkin-pago.png` | Check-in paso 2 (cobro multimétodo y tasa) | §5.2 |
| 9 | `09-cuentas-cliente.png` | «Cuenta de <nombre>»: movimientos y pagos | §7.2 |
| 10 | `10-pagar-deudas.png` | Modal «Pagar deudas» con deudas y cobros | §7.4 |
| 11 | `11-grupos-detalle.png` | Detalle de grupo (líder, estancias, «Cobrar grupo») | §8 |
| 12 | `12-mi-turno.png` | «Mi turno»: libro de ingresos e historial | §9.1 |
| 13 | `13-cierre-turno.png` | Diálogo «Cierre de turno» | §9.4 |
| 14 | `14-primera-toma.png` | Primera toma del sistema | §11 |

> No suba capturas con datos reales de huéspedes (nombres, cédulas, placas o
> referencias de pago): use datos de prueba o tape la información sensible.

---

## 14. Glosario rápido

- **Check-in**: registro de entrada del huésped; la habitación pasa a *Ocupada*.
- **Check-out**: salida del huésped; la reserva queda *Finalizada* y la habitación
  pasa a *Aseo*.
- **OP (Operativa por horas)**: estancia por bloque de horas con hora límite.
- **Aseo / Mantenimiento**: estados operativos que bloquean la habitación para
  nueva reserva hasta que se marque «Marcar limpia».
- **Deuda**: cargo pendiente de cobro.
- **Saldo a favor**: dinero a favor del cliente, usable para pagar o devolver.
- **Anticipo / Reserva paga**: cobro hecho antes del check-in; se descuenta al
  llegar para no cobrar dos veces la habitación.
- **Turno / Aperturista**: sesión de caja y quien la abrió (único que puede cerrarla).
- **Primera toma**: carga inicial del hotel al arrancar el sistema.
- **Libro INMV**: libro de huéspedes en formato requerido por el INMV.
