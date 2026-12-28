import 'package:flutter/material.dart';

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

  /// Habitaciones vendidas/comprometidas para hoy: ocupadas + reservadas que
  /// cubren hoy (coincide con el criterio de ocupación diaria de reportes).
  int get vendidas => ocupadas + reservadasHoy;

  factory ResumenHabitacionesGrid.desde(
    HostelEstado estado, {
    DateTime? ahora,
  }) {
    final hoy = ahora ?? DateTime.now();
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
    );
  }
}

/// Barra compacta de indicadores que se ubica centrada en la parte superior
/// del grid, al lado del selector de vista (Actual / Semana / Mes).
///
/// Cada chip tiene tooltip explicativo y los indicadores de cuentas permiten
/// abrir la sección de Cuentas con un clic ([onVerCuentas]).
class ResumenGridBar extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final r = ResumenHabitacionesGrid.desde(estado, ahora: ahora);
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

    final filaEstados = <Widget>[
      _chip(
        id: 'total',
        color: scheme.onSurface,
        label: 'Total',
        valor: '${r.total}',
        tooltip: 'Total de habitaciones activas: ${r.total}',
      ),
      _chip(
        id: 'ocupadas',
        color: colorOcupadas,
        label: null,
        valor: '${r.ocupadas}',
        tooltip:
            'Total de habitaciones ocupadas (incluye OP por horas): ${r.ocupadas}',
      ),
      _chip(
        id: 'aseo',
        color: colorAseo,
        label: null,
        valor: '${r.aseo}',
        tooltip: 'Total de habitaciones en aseo: ${r.aseo}',
      ),
      _chip(
        id: 'mantenimiento',
        color: colorMant,
        label: null,
        valor: '${r.mantenimiento}',
        tooltip: 'Total de habitaciones en mantenimiento: ${r.mantenimiento}',
      ),
      _chip(
        id: 'libres',
        color: scheme.primary,
        label: null,
        valor: '${r.libres}',
        tooltip:
            'Total de habitaciones libres / disponibles ahora: ${r.libres}',
      ),
    ];

    final filaVendidasCuentas = <Widget>[
      _chip(
        id: 'vendidas',
        color: colorVendidas,
        label: null,
        valor: '${r.vendidas}',
        tooltip: 'Total vendidas para hoy: ${r.vendidas} '
            '(${r.ocupadas} ocupadas + ${r.reservadasHoy} reservadas que cubren hoy)',
      ),
      _chip(
        id: 'reservas',
        color: colorReservas,
        label: null,
        valor: '${r.reservasTotales}',
        tooltip: 'Total de reservas activas sin check-in: ${r.reservasTotales} '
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
        tooltip: 'Saldo a favor disponible: ${formatoMoneda(r.montoAFavor)} en '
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
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _filaChips(filaEstados),
            const SizedBox(width: 12),
            _filaChips(filaVendidasCuentas),
          ],
        ),
      ),
    );
  }

  /// Una fila de chips: se ve completa y centrada cuando cabe en el espacio
  /// disponible y, si la ventana es muy angosta, se desplaza sin desbordar.
  Widget _filaChips(List<Widget> chips) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < chips.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            chips[i],
          ],
        ],
      ),
    );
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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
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
            const SizedBox(width: 4),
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
            const SizedBox(width: 5),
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
