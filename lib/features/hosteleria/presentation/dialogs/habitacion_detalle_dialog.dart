import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/hostel_cuentas_repository.dart';
import '../../data/hostel_estancia_calculos.dart';
import '../../data/hostel_whatsapp_vendidos_mensaje.dart';
import '../../data/metodo_pago_models.dart';
import '../../data/hosteleria_repository.dart';
import '../widgets/cuentas_estancia_card.dart';
import '../widgets/habitacion_detalle_cards.dart';
import '../widgets/observacion_estancia_card.dart';
import '../widgets/personas_estancia_card.dart';
import '../widgets/reserva_pago_resumen_card.dart';
import 'abonar_reserva_dialog.dart';
import 'asignar_grupo_dialog.dart';
import 'checkin_reserva_dialog.dart';
import 'dialogo_confirmacion.dart';
import 'ver_huesped_dialog.dart';
import 'pagar_cuenta_dialog.dart';

/// Detalle/acciones de una habitación: reservar, check-in (directo o desde
/// reserva), check-out, cancelar y estados de aseo/mantenimiento.
class HabitacionDetalleDialog extends StatefulWidget {
  const HabitacionDetalleDialog({
    super.key,
    required this.habitacion,
    required this.repo,
    required this.habitaciones,
    this.reserva,
    this.onReservaCreada,
    this.onCheckinRealizado,
    this.onReservaPagadaCreada,
    this.onRenovacionRealizada,
  });

  final Habitacion habitacion;
  final HosteleriaRepository repo;
  final List<Habitacion> habitaciones;
  final HostelReserva? reserva;
  final void Function(HostelReserva reserva)? onReservaCreada;

  /// Aviso al grupo de habitaciones vendidas tras un check-in concretado.
  final void Function(HostelReserva reserva, VentaHabitacionDatos datos)?
      onCheckinRealizado;

  /// Aviso al grupo de habitaciones vendidas cuando la reserva nace o queda
  /// pagada.
  final void Function(HostelReserva reserva, VentaHabitacionDatos datos)?
      onReservaPagadaCreada;

  /// Aviso al grupo de habitaciones vendidas tras renovar una estancia.
  final void Function(RenovacionEstanciaDatos datos)? onRenovacionRealizada;

  @override
  State<HabitacionDetalleDialog> createState() =>
      _HabitacionDetalleDialogState();
}

class _HabitacionDetalleDialogState extends State<HabitacionDetalleDialog> {
  bool _cargando = false;

  /// Marca si se agregaron personas/vehículos para refrescar el grid al cerrar.
  bool _cambios = false;

  /// El panel de cuentas arranca abierto y se pliega desde la esquina superior
  /// derecha del modal.
  bool _cuentasExpandidas = true;

  ReservaPagoInfo? _infoPagoReserva;
  double _favorDisponibleReserva = 0;
  bool _cargandoPagoReserva = false;
  String _errorPagoReserva = '';

  @override
  void initState() {
    super.initState();
    _cargarPagoReserva();
  }

  Future<void> _cargarPagoReserva() async {
    final r = widget.reserva;
    if (r == null || r.estado != HostelReservaEstado.reservada) return;
    setState(() {
      _cargandoPagoReserva = true;
      _errorPagoReserva = '';
    });
    try {
      final info = await widget.repo.cuentas.infoPagoReserva(r.id);
      final pendientes =
          await widget.repo.cuentas.pendientesPorHuesped(r.huespedId);
      final favor = pendientes
          .where((c) => c.esFavor)
          .fold<double>(0, (sum, c) => sum + c.saldoPendiente);
      if (!mounted) return;
      setState(() {
        _infoPagoReserva = info;
        _favorDisponibleReserva = favor;
        _cargandoPagoReserva = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoPagoReserva = false;
        _errorPagoReserva = 'No se pudo leer el pago de la reserva: $e';
      });
    }
  }

  Future<void> _abrirAbonoReserva() async {
    final r = widget.reserva;
    if (r == null) return;
    final resultado = await showAbonarReservaDialog(
      context,
      repo: widget.repo,
      reserva: r,
      habitacion: widget.habitacion,
    );
    if (resultado == null || !mounted) return;
    setState(() => _cambios = true);
    await _cargarPagoReserva();
    // Si el abono completó el pago de la reserva, avisar al grupo de
    // habitaciones vendidas.
    final info = _infoPagoReserva;
    if (resultado.huboCobro && info != null && info.pagada) {
      widget.onReservaPagadaCreada?.call(
        r,
        VentaHabitacionDatos(
          habitacionNumero: null,
          tipoHabitacion: widget.habitacion.tipo ?? '',
          titularNombre: r.huespedNombre ?? '',
          esOp: r.modalidad == ModalidadEstancia.horas,
          costoHabitacion: info.pagado + info.pendiente,
          lineas: resultado.lineas,
          saldoAFavorUsado: resultado.saldoAFavorUsado,
        ),
      );
    }
  }

  Future<void> _confirmarCancelarReserva() async {
    final r = widget.reserva;
    if (r == null) return;
    final pagado = _infoPagoReserva?.pagado ?? 0;
    final mensaje = pagado > 0.005
        ? 'La reserva de la habitación ${widget.habitacion.numero} quedará '
            'cancelada y se cerrarán sus cargos pendientes de habitación sin '
            'deuda pendiente. Los ${formatoMoneda(pagado)} ya cobrados quedan '
            'en el historial de pagos (no se devuelven automáticamente).'
        : '¿Está seguro de que desea cancelar la reserva de la habitación '
            '${widget.habitacion.numero}?';
    final ok = await showDialogoConfirmacion(
      context,
      titulo: 'Confirmar cancelación de reserva',
      mensaje: mensaje,
      textoConfirmar: 'Sí, cancelar reserva',
      colorConfirmar: Theme.of(context).colorScheme.error,
    );
    if (!mounted || !ok) return;
    await _ejecutar(() => widget.repo.cancelarReserva(r.id));
  }

  Future<void> _abrir(CheckinModo modo) async {
    setState(() => _cargando = true);
    final ok = await showCheckinReservaDialog(
      context,
      repo: widget.repo,
      habitaciones: widget.habitaciones,
      modo: modo,
      habitacionFija: widget.habitacion,
      reservaExistente: widget.reserva,
      onReservaCreada: widget.onReservaCreada,
      onCheckinRealizado: widget.onCheckinRealizado,
      onReservaPagadaCreada: widget.onReservaPagadaCreada,
    );
    if (!mounted) return;
    setState(() => _cargando = false);
    if (ok) Navigator.pop(context, true);
  }

  Future<void> _ejecutar(Future<void> Function() accion) async {
    setState(() => _cargando = true);
    try {
      await accion();
    } catch (e) {
      if (!mounted) return;
      setState(() => _cargando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: SelectableText(
            e.toString().replaceFirst('Exception: ', ''),
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _cargando = false);
    Navigator.pop(context, true);
  }

  Future<void> _anularCheckIn() async {
    final r = widget.reserva;
    if (r == null) return;
    final resultado = await showDialog<_AnulacionCheckInResultado>(
      context: context,
      builder: (_) => _AnularCheckInDialog(
        habitacionNumero: widget.habitacion.numero,
        esCheckinDirecto: r.esCheckinDirecto,
      ),
    );
    if (resultado == null || !mounted) return;
    await _ejecutar(() => widget.repo.anularCheckIn(
          r.id,
          cancelarReserva: resultado.cancelarReserva,
        ));
  }

  Future<void> _verTitular() async {
    final r = widget.reserva;
    if (r == null) return;
    try {
      final huesped = await widget.repo.getHuespedById(r.huespedId);
      if (!mounted) return;
      if (huesped == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se encontró la ficha del titular.')),
        );
        return;
      }
      final editado = await showVerHuespedDialog(
        context,
        repo: widget.repo,
        huesped: huesped,
      );
      // Si se editó y guardó desde la vista de lectura, cerrar el modal para
      // que la tarjeta del grid tome el nombre nuevo.
      if (editado == true && mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: SelectableText('No se pudo abrir la ficha: $e')),
      );
    }
  }

  Future<void> _asignarGrupo() async {
    final r = widget.reserva;
    if (r == null) return;
    final ok = await showAsignarGrupoDialog(
      context,
      repo: widget.repo,
      reservaId: r.id,
      grupoIdActual: r.grupoId,
      grupoNombreActual: r.grupoNombre,
    );
    if (ok && mounted) {
      // Cerrar para refrescar el grid (nombre/color de grupo) en el caller.
      Navigator.pop(context, true);
    }
  }

  Future<void> _renovarEstancia() async {
    final r = widget.reserva;
    if (r == null) return;
    final costoNoche = widget.habitacion.costo ?? 0;
    final resultado = await showDialog<_RenovacionResultado>(
      context: context,
      builder: (_) => _RenovarEstanciaDialog(
        habitacionNumero: widget.habitacion.numero,
        costoNoche: costoNoche,
        salidaActual: r.salidaOperativa,
      ),
    );
    if (resultado == null || !mounted) return;
    setState(() => _cargando = true);
    try {
      final renovacion = await widget.repo.renovarEstancia(
        reservaId: r.id,
        noches: resultado.noches,
      );
      if (!mounted) return;
      var pagado = !resultado.cobrarAhora;
      if (resultado.cobrarAhora) {
        final resumen = await widget.repo.cuentas.resumen(r.huespedId);
        final deudas = resumen.cuentas
            .where((c) => c.esDeuda && c.pendiente && c.saldoPendiente > 0.005)
            .toList();
        if (deudas.isNotEmpty && mounted) {
          pagado = await showPagarCuentasDialog(
            context,
            repo: widget.repo,
            cuentas: deudas,
            resumen: resumen,
          );
        } else {
          pagado = true;
        }
      }
      if (!pagado) {
        await widget.repo.revertirRenovacion(
          reservaId: r.id,
          fechaSalidaAnterior: renovacion.fechaSalidaAnterior,
          cuentaId: renovacion.cuentaId,
        );
        if (!mounted) return;
        setState(() => _cargando = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Renovación cancelada: no se registró el pago.'),
          ),
        );
        return;
      }
      if (!mounted) return;
      Navigator.pop(context, true);
      String? detallesPago;
      if (pagado && resultado.cobrarAhora) {
        try {
          final pago = await widget.repo.cuentas.ultimoPagoDeHuesped(
              r.huespedId);
          if (pago != null) {
            final notasDetalles =
                detallesPagoDesdeNotas(pago.notas);
            if (notasDetalles.isNotEmpty) {
              detallesPago =
                  '${MetodoPago.nombreDe(pago.metodo ?? '')} $notasDetalles';
            }
          }
        } catch (_) {
          detallesPago = null;
        }
      }
      widget.onRenovacionRealizada?.call(RenovacionEstanciaDatos(
        habitacionNumero: widget.habitacion.numero,
        titularNombre: widget.reserva?.huespedNombre ?? '',
        noches: resultado.noches,
        costoNoche: widget.habitacion.costo ?? 0,
        salidaAnterior: renovacion.fechaSalidaAnterior,
        nuevaSalida: renovacion.reserva.fechaSalida,
        estaPagado: pagado,
        detallesPago: detallesPago,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _cargando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: SelectableText('Error al renovar: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hab = widget.habitacion;
    final r = widget.reserva;
    final scheme = Theme.of(context).colorScheme;
    final enAseo = hab.enAseo;
    final enMantenimiento = hab.enMantenimiento;
    final bloqueada = enAseo || enMantenimiento;
    final titulo = switch (r?.estado) {
      HostelReservaEstado.ocupada => 'Estancia en curso',
      HostelReservaEstado.reservada => 'Reserva de habitación',
      _ => 'Detalle de habitación',
    };
    final ocupada = r != null && r.estado == HostelReservaEstado.ocupada;
    final puedeAsignarGrupo =
        r != null && r.estado != HostelReservaEstado.finalizada;

    final detalles = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (r != null) ...[
          ReservaDetalleCard(
            habitacion: hab,
            reserva: r,
            onVerTitular: _verTitular,
            onAsignarGrupo: puedeAsignarGrupo ? _asignarGrupo : null,
          ),
          if (r.estado == HostelReservaEstado.reservada) ...[
            const SizedBox(height: 12),
            ReservaPagoResumenCard(
              info: _infoPagoReserva,
              favorDisponible: _favorDisponibleReserva,
              cargando: _cargandoPagoReserva,
              onCobrar:
                  _cargando || _cargandoPagoReserva ? null : _abrirAbonoReserva,
            ),
            if (_errorPagoReserva.isNotEmpty) ...[
              const SizedBox(height: 6),
              SelectableText(
                _errorPagoReserva,
                style: TextStyle(color: scheme.error, fontSize: 12),
              ),
            ],
          ],
          const SizedBox(height: 12),
          PersonasEstanciaCard(
            reserva: r,
            repo: widget.repo,
            capacidadMax: hab.maxPersonas,
            onChanged: () => _cambios = true,
          ),
        ] else
          EstadoDetalleCard(habitacion: hab),
        if (ocupada) ...[
          const SizedBox(height: 12),
          ObservacionEstanciaCard(
            reserva: r,
            repo: widget.repo,
            onGuardada: () => Navigator.pop(context, true),
          ),
        ],
        if (_cargando) const LinearProgressIndicator(),
      ],
    );

    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(titulo)),
          if (ocupada)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip:
                  _cuentasExpandidas ? 'Ocultar cuentas' : 'Mostrar cuentas',
              icon: Icon(
                _cuentasExpandidas
                    ? Icons.visibility_off_outlined
                    : Icons.receipt_long_outlined,
                size: 20,
              ),
              onPressed: () =>
                  setState(() => _cuentasExpandidas = !_cuentasExpandidas),
            ),
        ],
      ),
      content: ocupada
          ? SizedBox(
              width: 900,
              height: 520,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(right: 12),
                      child: detalles,
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    alignment: Alignment.centerRight,
                    child: _cuentasExpandidas
                        ? SizedBox(
                            width: 372,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    color: scheme.outlineVariant,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: SingleChildScrollView(
                                  child: CuentasEstanciaCard(
                                    reserva: r,
                                    repo: widget.repo,
                                  ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox(width: 0),
                  ),
                ],
              ),
            )
          : SizedBox(
              width: 520,
              child: SingleChildScrollView(child: detalles),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _cambios),
          child: const Text('Cerrar'),
        ),
        if (bloqueada)
          FilledButton.icon(
            icon: const Icon(Icons.cleaning_services_outlined),
            label: const Text('Marcar limpia'),
            onPressed: _cargando
                ? null
                : () => _ejecutar(() => widget.repo.marcarLimpia(hab.id)),
          )
        else if (r == null) ...[
          OutlinedButton.icon(
            icon: const Icon(Icons.event_available),
            label: const Text('Reservar'),
            onPressed: _cargando ? null : () => _abrir(CheckinModo.reserva),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.login),
            label: const Text('Check-in directo'),
            onPressed:
                _cargando ? null : () => _abrir(CheckinModo.checkinDirecto),
          ),
          TextButton.icon(
            icon: const Icon(Icons.cleaning_services_outlined, size: 18),
            label: const Text('Aseo'),
            onPressed: _cargando
                ? null
                : () => _ejecutar(() => widget.repo.enviarAAseo(hab.id)),
          ),
          TextButton.icon(
            icon: const Icon(Icons.build_outlined, size: 18),
            label: const Text('Mantenimiento'),
            onPressed: _cargando
                ? null
                : () =>
                    _ejecutar(() => widget.repo.ponerEnMantenimiento(hab.id)),
          ),
        ] else ...[
          if (r.estado == HostelReservaEstado.reservada)
            FilledButton.icon(
              icon: const Icon(Icons.login),
              label: const Text('Check-in'),
              onPressed: _cargando
                  ? null
                  : () => _abrir(CheckinModo.checkinDesdeReserva),
            )
          else if (r.estado == HostelReservaEstado.ocupada) ...[
            if (r.modalidad == ModalidadEstancia.noche)
              OutlinedButton.icon(
                icon: const Icon(Icons.event_repeat_outlined),
                label: const Text('Renovar'),
                onPressed: _cargando
                    ? null
                    : () async {
                        final ok = await showDialogoConfirmacion(
                          context,
                          titulo: 'Confirmar renovación',
                          mensaje:
                              '¿Está seguro de que desea renovar la estancia '
                              'de la habitación ${widget.habitacion.numero}?',
                          textoConfirmar: 'Sí, renovar',
                        );
                        if (!mounted || !ok) return;
                        await _renovarEstancia();
                      },
              ),
            FilledButton.icon(
              icon: const Icon(Icons.logout),
              label: const Text('Check-out'),
              onPressed: _cargando
                  ? null
                  : () async {
                      final ok = await showDialogoConfirmacion(
                        context,
                        titulo: 'Confirmar check-out',
                        mensaje: '¿Está seguro de que desea hacer check-out de '
                            'la habitación ${widget.habitacion.numero}?',
                        textoConfirmar: 'Sí, hacer check-out',
                        colorConfirmar: scheme.error,
                      );
                      if (!mounted || !ok) return;
                      await _ejecutar(() => widget.repo.realizarCheckOut(
                            r.id,
                            habitacionId: hab.id,
                          ));
                    },
            ),
            TextButton.icon(
              icon: const Icon(Icons.undo, size: 18),
              label: const Text('Anular check-in'),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: _cargando ? null : _anularCheckIn,
            ),
          ],
          if (r.estado == HostelReservaEstado.reservada)
            TextButton.icon(
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancelar reserva'),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: _cargando ? null : _confirmarCancelarReserva,
            ),
        ],
      ],
    );
  }
}

class _AnulacionCheckInResultado {
  const _AnulacionCheckInResultado({required this.cancelarReserva});

  final bool cancelarReserva;
}

class _AnularCheckInDialog extends StatefulWidget {
  const _AnularCheckInDialog({
    required this.habitacionNumero,
    required this.esCheckinDirecto,
  });

  final String habitacionNumero;
  final bool esCheckinDirecto;

  @override
  State<_AnularCheckInDialog> createState() => _AnularCheckInDialogState();
}

class _AnularCheckInDialogState extends State<_AnularCheckInDialog> {
  bool _cancelarReserva = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final esDirecto = widget.esCheckinDirecto;
    return AlertDialog(
      title: Text('Anular check-in · Hab. ${widget.habitacionNumero}'),
      content: SizedBox(
        width: 430,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              esDirecto
                  ? 'Esta estancia se registró como check-in directo, sin '
                      'reserva previa. Se revertirá el cargo de la habitación '
                      'y los pagos aplicados a ese cargo; la habitación '
                      'quedará libre.'
                  : 'Se revertirán los cobros hechos durante el check-in. '
                      'Los anticipos pagados antes de ingresar se conservan: '
                      'la estancia volverá a estado reservada y solo quedará '
                      'pendiente la diferencia de habitación (si se cancela '
                      'la reserva, los anticipos quedan en el historial de '
                      'pagos y sin deuda pendiente).',
            ),
            if (!esDirecto) ...[
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _cancelarReserva,
                title: const Text('Cancelar también la reserva'),
                subtitle: Text(_cancelarReserva
                    ? 'La habitación quedará libre'
                    : 'La estancia quedará como reservada'),
                onChanged: (v) => setState(() => _cancelarReserva = v),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'No se puede anular si el pago del check-in ya se usó para '
              'otros cargos o si su saldo a favor ya fue consumido.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Volver'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          icon: const Icon(Icons.undo),
          label: const Text('Anular check-in'),
          onPressed: () => Navigator.pop(
            context,
            _AnulacionCheckInResultado(
              cancelarReserva: esDirecto || _cancelarReserva,
            ),
          ),
        ),
      ],
    );
  }
}

class _RenovacionResultado {
  const _RenovacionResultado({
    required this.noches,
    required this.cobrarAhora,
  });
  final int noches;
  final bool cobrarAhora;
}

class _RenovarEstanciaDialog extends StatefulWidget {
  const _RenovarEstanciaDialog({
    required this.habitacionNumero,
    required this.costoNoche,
    required this.salidaActual,
  });

  final String habitacionNumero;
  final double costoNoche;
  final DateTime salidaActual;

  @override
  State<_RenovarEstanciaDialog> createState() => _RenovarEstanciaDialogState();
}

class _RenovarEstanciaDialogState extends State<_RenovarEstanciaDialog> {
  int _noches = 1;
  bool _cobrarAhora = true;

  double get _total => widget.costoNoche * _noches;

  DateTime get _nuevaSalida => salidaRenovada(widget.salidaActual, _noches);

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  void _confirmar() {
    Navigator.pop(
      context,
      _RenovacionResultado(
        noches: _noches,
        cobrarAhora: _cobrarAhora,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('Renovar Hab. ${widget.habitacionNumero}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Salida actual: ${_fmt(widget.salidaActual)}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(child: Text('Noches a agregar')),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: _noches <= 1
                      ? null
                      : () => setState(() {
                            _noches--;
                          }),
                ),
                Text('$_noches',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () => setState(() {
                    _noches++;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nueva salida',
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant)),
                      Text(_fmt(_nuevaSalida),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('Total',
                          style: TextStyle(
                              fontSize: 11, color: scheme.onSurfaceVariant)),
                      Text(formatoMoneda(_total),
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: scheme.primary)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _cobrarAhora,
              title: const Text('Cobrar ahora'),
              subtitle: Text(_cobrarAhora
                  ? 'Registrar pago en efectivo'
                  : 'Dejar como deuda pendiente'),
              onChanged: (v) => setState(() => _cobrarAhora = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _confirmar,
          child: Text(_cobrarAhora ? 'Renovar y cobrar' : 'Renovar'),
        ),
      ],
    );
  }
}
