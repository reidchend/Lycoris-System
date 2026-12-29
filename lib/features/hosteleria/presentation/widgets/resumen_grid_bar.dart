import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/habitacion_models.dart';
import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/hosteleria_providers.dart';

/// Cálculo puro del resumen superior del grid de habitaciones.
///
/// Los estados visibles en el grid ([ocupadas], [reservadasHoy], [aseo],
/// [mantenimiento], [libres]) son excluyentes entre sí y suman [total], usando
/// la misma prioridad y fechas que `HostelEstado.reservasPorHabitacion` y
/// `estadoVisualHabitacion`.
///
/// Cuando se proporciona [fechaAperturaTurno], [vendidas] cuenta las reservas
/// cuyo `creadoEn` cae dentro del turno actual (desde la apertura del turno
/// hasta ahora), en lugar de usar el criterio diario (ocupadas + reservadas
/// de hoy).
class ResumenHabitacionesGrid {
  const ResumenHabitacionesGrid({
    required this.total,
    required this.ocupadas,
    required this.reservadasHoy,
    required this.aseo,
    required this.mantenimiento,
    required this.libres,
    required this.reservasTotales,
    required this.cuentasPendientes,
    required this.montoPendiente,
    required this.clientesConDeuda,
    required this.saldosAFavor,
    required this.montoAFavor,
    required this.clientesConFavor,
    required this.vendidasTurno,
  });

  /// Total de habitaciones activas.
  final int total;

  /// Habitaciones con estancia en estado `ocupada` (incluye OP por horas).
  final int ocupadas;

  /// Habitaciones con reserva pendiente que cubre el día de hoy (se pintan
  /// en naranja en el grid).
  final int reservadasHoy;

  /// Habitaciones libres de estancia cuyo estado operativo es `aseo`.
  final int aseo;

  /// Habitaciones libres de estancia cuyo estado operativo es `mantenimiento`.
  final int mantenimiento;

  /// Habitaciones disponibles ahora (sin reserva/estancia pintada hoy y sin
  /// estar en aseo ni mantenimiento).
  final int libres;

  /// Total de reservas en estado `reservada` (pendientes de check-in, de hoy
  /// o de próximas fechas).
  final int reservasTotales;

  /// Cantidad de asientos de deuda pendientes en todos los clientes.
  final int cuentasPendientes;

  /// Monto total pendiente por cobrar.
  final double montoPendiente;

  /// Clientes distintos con deuda pendiente.
  final int clientesConDeuda;

  /// Cantidad de asientos de saldo a favor disponibles.
  final int saldosAFavor;

  /// Monto total de saldo a favor disponible.
  final double montoAFavor;

  /// Clientes distintos con saldo a favor disponible.
  final int clientesConFavor;

  /// Habitaciones vendidas durante el turno actual: reservas con `creadoEn`
  /// desde la apertura del turno hasta ahora que ocupan habitación. Si no se
  /// conoce la apertura del turno, cae al criterio diario
  /// (`ocupadas + reservadasHoy`).
  final int vendidasTurno;

  /// Compatibilidad: coincide con [vendidasTurno] cuando se conoce el turno,
  /// o usa el criterio diario si no.
  int get vendidas => vendidasTurno;

  factory ResumenHabitacionesGrid.desde(
    HostelEstado estado, {
    DateTime? ahora,
    DateTime? fechaAperturaTurno,
  }) {
    final ref = ahora ?? DateTime.now();
    final hoy = DateTime(ref.year, ref.month, ref.day);
    final pintadas = <int, HostelReserva>{};
    for (final r in estado.reservasActivas) {
      if (!r.ocupaHabitacion) continue;
      if (r.estado != HostelReservaEstado.ocupada && !r.cubreDia(hoy)) continue;
      final previa = pintadas[r.habitacionId];
      // Si hubiera más de una, la ocupada manda sobre la reservada (misma
      // tarjeta física de la habitación).
      if (previa == null || previa.estado != HostelReservaEstado.ocupada) {
        pintadas[r.habitacionId] = r;
      }
    }

    var ocupadas = 0;
    var reservadasHoy = 0;
    var aseo = 0;
    var mantenimiento = 0;
    var libres = 0;
    for (final h in estado.habitaciones) {
      final r = pintadas[h.id];
      if (r != null && r.estado == HostelReservaEstado.ocupada) {
        ocupadas++;
      } else if (r != null && r.estado == HostelReservaEstado.reservada) {
        reservadasHoy++;
      } else if (h.estado == EstadoHabitacion.aseo) {
        aseo++;
      } else if (h.estado == EstadoHabitacion.mantenimiento) {
        mantenimiento++;
      } else {
        libres++;
      }
    }

    // Vendidas durante el turno: reservas creadas desde la apertura del turno
    // hasta ahora que ocupan habitación. Si no se conoce la apertura del
    // turno, cae al criterio diario (ocupadas + reservadas de hoy).
    int vendidasTurno;
    if (fechaAperturaTurno != null) {
      vendidasTurno = estado.reservasActivas.where((r) {
        if (!r.ocupaHabitacion) return false;
        final creado = r.creadoEn;
        if (creado == null) return false;
        return !creado.isBefore(fechaAperturaTurno);
      }).length;
    } else {
      vendidasTurno = ocupadas + reservadasHoy;
    }

    final c = estado.totalesCuentas;
    return ResumenHabitacionesGrid(
      total: estado.habitaciones.length,
      ocupadas: ocupadas,
      reservadasHoy: reservadasHoy,
      aseo: aseo,
      mantenimiento: mantenimiento,
      libres: libres,
      reservasTotales: estado.reservasActivas
          .where((r) => r.estado == HostelReservaEstado.reservada)
          .length,
      cuentasPendientes: c.deudaCantidad,
      montoPendiente: c.deudaTotal,
      clientesConDeuda: c.deudaClientes,
      saldosAFavor: c.favorCantidad,
      montoAFavor: c.favorTotal,
      clientesConFavor: c.favorClientes,
      vendidasTurno: vendidasTurno,
    );
  }
}

/// Barra compacta de indicadores que se ubica centrada en la parte superior
/// del grid, al lado del selector de vista (Actual / Semana / Mes).
///
/// Cada chip tiene tooltip explicativo y los indicadores de cuentas permiten
/// abrir la sección de Cuentas con un clic ([onVerCuentas]).
class ResumenGridBar extends ConsumerWidget {
  const ResumenGridBar({
    super.key,
    required this.estado,
    this.onVerCuentas,
    this.ahora,
  });

  final HostelEstado estado;
  final VoidCallback? onVerCuentas;

  /// Reloj opcional para pruebas deterministas; por defecto usa `DateTime.now()`.
  final DateTime? ahora;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ResumenHabitacionesGrid.desde(estado, ahora: ahora);

    // Intentar obtener la fecha de apertura del turno abierto para contar
    // las habitaciones vendidas durante el turno en lugar de solo para hoy.
    DateTime? fechaAperturaTurno;
    try {
      final turno = ref.watch(hostelTurnoAbiertoProvider).valueOrNull;
      if (turno != null && turno.abiertaEn != null) {
        fechaAperturaTurno = DateTime.tryParse(turno.abiertaEn!)?.toLocal();
      }
    } catch (_) {
      // Si el proveedor aún no tiene datos, se usa el criterio diario.
    }
    final rTurno = ResumenHabitacionesGrid.desde(
      estado,
      ahora: ahora,
      fechaAperturaTurno: fechaAperturaTurno,
    );

    final scheme = Theme.of(context).colorScheme;
    final colorOcupadas = appColor(context, 'success');
    final colorAseo = appColor(context, 'aseo');
    final colorVendidas = appColor(context, 'info');
    final colorReservas = appColor(context, 'warning');
    final colorDeuda = r.cuentasPendientes > 0
        ? appColor(context, 'error')
        : scheme.onSurfaceVariant;
    final colorFavor = r.montoAFavor > 0.005
        ? appColor(context, 'success')
        : scheme.onSurfaceVariant;
    final colorMant = scheme.onSurfaceVariant;

    // Una sola fila compacta: el color identifica cada indicador y el nombre
    // se muestra en el tooltip al pasar el cursor. Solo conservan etiqueta
    // visible las cuentas pendientes y el saldo a favor.
    final chips = <Widget>[
      _chip(
        id: 'total',
        color: scheme.onSurface,
        label: null,
        valor: '${r.total}',
        tooltip: 'Total: ${r.total} habitaciones activas',
      ),
      _chip(
        id: 'ocupadas',
        color: colorOcupadas,
        label: null,
        valor: '${r.ocupadas}',
        tooltip:
            'Ocupadas: ${r.ocupadas} habitaciones (incluye OP por horas)',
      ),
      _chip(
        id: 'aseo',
        color: colorAseo,
        label: null,
        valor: '${r.aseo}',
        tooltip: 'Aseo: ${r.aseo} habitaciones en limpieza',
      ),
      _chip(
        id: 'mantenimiento',
        color: colorMant,
        label: null,
        valor: '${r.mantenimiento}',
        tooltip: 'Mantenimiento: ${r.mantenimiento} habitaciones',
      ),
      _chip(
        id: 'libres',
        color: scheme.primary,
        label: null,
        valor: '${r.libres}',
        tooltip: 'Libres: ${r.libres} habitaciones disponibles ahora',
      ),
      _chip(
        id: 'vendidas',
        color: colorVendidas,
        label: null,
        valor: '${rTurno.vendidasTurno}',
        tooltip: fechaAperturaTurno != null
            ? 'Vendidas en el turno: ${rTurno.vendidasTurno} habitaciones '
                'desde ${_fmtHora(fechaAperturaTurno)}'
            : 'Vendidas: ${r.vendidas} para hoy '
                '(${r.ocupadas} ocupadas + ${r.reservadasHoy} reservadas hoy)',
      ),
      _chip(
        id: 'reservas',
        color: colorReservas,
        label: null,
        valor: '${r.reservasTotales}',
        tooltip: 'Reservas: ${r.reservasTotales} activas sin check-in '
            '(${r.reservadasHoy} cubren hoy)',
      ),
      _chip(
        id: 'cuentas',
        color: colorDeuda,
        label: 'Cuentas pend.',
        valor: '${r.cuentasPendientes}',
        extra: formatoMoneda(r.montoPendiente),
        tooltip: 'Cuentas pendientes: ${r.cuentasPendientes} cargos por '
            '${formatoMoneda(r.montoPendiente)} en ${r.clientesConDeuda} '
            'clientes${onVerCuentas != null ? ' · Clic para ver cuentas' : ''}',
        onTap: onVerCuentas,
      ),
      _chip(
        id: 'favor',
        color: colorFavor,
        label: 'Saldo a favor',
        valor: formatoMoneda(r.montoAFavor),
        tooltip: 'Saldo a favor: ${formatoMoneda(r.montoAFavor)} disponible en '
            '${r.saldosAFavor} asientos de ${r.clientesConFavor} clientes'
            '${onVerCuentas != null ? ' · Clic para ver cuentas' : ''}',
        onTap: onVerCuentas,
      ),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      // Un único scroll horizontal: se ve completa y centrada cuando cabe y,
      // en ventanas muy angostas, se desplaza sin desbordar.
      child: SingleChildScrollView(
        key: const ValueKey('resumen_scroll'),
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < chips.length; i++) ...[
              if (i > 0) const SizedBox(width: 3),
              chips[i],
            ],
          ],
        ),
      ),
    );
  }

  /// Formatea una fecha/hora como HH:MM para el tooltip del turno.
  String _fmtHora(DateTime d) {
    String p(int v) => v.toString().padLeft(2, '0');
    return '${p(d.hour)}:${p(d.minute)}';
  }

  Widget _chip({
    required String id,
    required Color color,
    required String? label,
    required String valor,
    required String tooltip,
    String? extra,
    VoidCallback? onTap,
  }) {
    final contenido = Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 3),
          if (label != null) ...[
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
            const SizedBox(width: 3),
          ],
          Text(
            valor,
            key: ValueKey('resumen_valor_$id'),
            maxLines: 1,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          if (extra != null) ...[
            const SizedBox(width: 4),
            Text(
              extra,
              key: ValueKey('resumen_extra_$id'),
              maxLines: 1,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ],
      ),
    );

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('resumen_chip_$id'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(15),
          child: contenido,
        ),
      ),
    );
  }
}
