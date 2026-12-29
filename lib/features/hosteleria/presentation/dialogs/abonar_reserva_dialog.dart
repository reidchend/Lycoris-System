/// Modal para cobrar o abonar a una reserva que todavía está en estado
/// `reservada` ("dejar reserva paga" después de haberla creado).
///
/// Reutiliza `ReservaPagoAnticipadoSeccion` (multi-método USD/Bs, tasa editable
/// y saldo a favor) y llama a `HosteleriaRepository.registrarAbonoReserva`, que
/// crea/concilia el cargo de habitación y guarda el pago dentro de una sola
/// transacción marcado como anticipo.
library;

import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/hostel_cuentas_repository.dart';
import '../../data/hostel_estancia_calculos.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../widgets/reserva_pago_anticipado_seccion.dart';
import '../widgets/reserva_pago_resumen_card.dart';

/// Resultado del cobro de una reserva: permite al llamador avisar al grupo
/// de habitaciones vendidas cuando el abono completó el pago.
class AbonoReservaResultado {
  const AbonoReservaResultado({
    required this.huboCobro,
    this.lineas = const [],
    this.saldoAFavorUsado = 0,
  });

  final bool huboCobro;
  final List<LineaPago> lineas;
  final double saldoAFavorUsado;
}

Future<AbonoReservaResultado?> showAbonarReservaDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required HostelReserva reserva,
  required Habitacion habitacion,
}) async {
  final resultado = await showDialog<AbonoReservaResultado>(
    context: context,
    builder: (_) => AbonarReservaDialog(
      repo: repo,
      reserva: reserva,
      habitacion: habitacion,
    ),
  );
  return resultado;
}

class AbonarReservaDialog extends StatefulWidget {
  const AbonarReservaDialog({
    super.key,
    required this.repo,
    required this.reserva,
    required this.habitacion,
  });

  final HosteleriaRepository repo;
  final HostelReserva reserva;
  final Habitacion habitacion;

  @override
  State<AbonarReservaDialog> createState() => _AbonarReservaDialogState();
}

class _AbonarReservaDialogState extends State<AbonarReservaDialog> {
  ReservaPagoInfo? _info;
  double _favorDisponible = 0;
  double _totalEstimado = 0;
  AnticipoReservaSeleccion _sel = const AnticipoReservaSeleccion(
    activo: true,
    lineas: [],
    usarSaldoFavor: false,
    favorDisponible: 0,
  );
  bool _cargando = true;
  bool _guardando = false;
  bool _huboCobro = false;
  AbonoReservaResultado? _resultado;
  int _version = 0;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final info = await widget.repo.cuentas.infoPagoReserva(widget.reserva.id);
      final pendientes = await widget.repo.cuentas
          .pendientesPorHuesped(widget.reserva.huespedId);
      final favor = pendientes
          .where((c) => c.esFavor)
          .fold<double>(0, (sum, c) => sum + c.saldoPendiente);
      final modalidad = widget.reserva.modalidad;
      final costo = await widget.repo.costoPorHabitacion(
        widget.reserva.habitacionId,
        modalidad: modalidad,
      );
      final noches = modalidad == ModalidadEstancia.noche
          ? nochesEntre(widget.reserva.fechaIngreso, widget.reserva.fechaSalida)
          : 1;
      final base = costo * (noches < 1 ? 1 : noches);
      final totalEstimado = base +
          (widget.reserva.colchonAdicional ? costoColchonAdicional : 0.0);
      if (!mounted) return;
      setState(() {
        _info = info;
        _favorDisponible = favor;
        _totalEstimado = totalEstimado;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudo cargar el estado de pago: $e';
      });
    }
  }

  double get _totalReferencia {
    final i = _info;
    if (i != null && i.tieneCargo) {
      return i.pagado + i.pendiente;
    }
    return _totalEstimado;
  }

  Future<void> _registrar() async {
    final pago = _sel.construirPago(notaOrigen: notaOrigenAnticipoReserva);
    if (pago == null) {
      setState(() {
        _error =
            'Agregue un monto a cobrar (efectivo, bolívares, otro método o '
            'saldo a favor) antes de registrar.';
      });
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      // Saldo a favor que este cobro puede consumir (lo que falta de cargo).
      final bruto = _totalReferencia - (_info?.pagado ?? 0);
      final restanteAntes = bruto < 0 ? 0.0 : bruto;
      final saldoUsado = _sel.usarSaldoFavor && _sel.favorDisponible > 0.005
          ? (_sel.favorDisponible < restanteAntes
              ? _sel.favorDisponible
              : restanteAntes)
          : 0.0;
      final resultado = AbonoReservaResultado(
        huboCobro: true,
        lineas: [..._sel.lineas],
        saldoAFavorUsado: saldoUsado,
      );
      await widget.repo.registrarAbonoReserva(
        widget.reserva.id,
        pago: pago,
      );
      if (!mounted) return;
      _huboCobro = true;
      _resultado = resultado;
      setState(() {
        _guardando = false;
        _version++;
        _sel = const AnticipoReservaSeleccion(
          activo: true,
          lineas: [],
          usarSaldoFavor: false,
          favorDisponible: 0,
        );
      });
      await _cargar();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pago de reserva registrado en el turno actual.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo registrar el pago: '
            '${e.toString().replaceFirst('Exception: ', '')}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reserva;
    final totalEstanciaTxt = _totalEstimado > 0.005
        ? 'Importe estimado de habitación: ${formatoMoneda(_totalEstimado)}'
        : '';
    return AlertDialog(
      title: Text('Pago de reserva · Hab. ${widget.habitacion.numero}'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${r.huespedNombre ?? 'Titular'} · '
                '${r.modalidad == ModalidadEstancia.noche ? 'Por noche' : 'Por horas'}',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (totalEstanciaTxt.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  totalEstanciaTxt,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              ReservaPagoResumenCard(
                info: _info,
                favorDisponible: _favorDisponible,
                cargando: _cargando,
                onCobrar: null,
              ),
              const SizedBox(height: 12),
              ReservaPagoAnticipadoSeccion(
                key: ValueKey('abono_reserva_${r.id}_$_version'),
                repo: widget.repo,
                total: _totalReferencia,
                titularId: r.huespedId,
                mostrarCheckbox: false,
                titulo: 'Cobrar ahora (pago completo o abono)',
                descripcion:
                    'Sugerencia: se carga lo que falta por pagar. Puede editar '
                    'el monto para dejar un abono menor o usar varios métodos.',
                onChanged: (sel) => _sel = sel,
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 10),
                SelectableText(
                  _error,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando
              ? null
              : () => Navigator.pop(
                  context, _huboCobro ? _resultado : null),
          child: Text(_huboCobro ? 'Listo' : 'Cancelar'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.paid_outlined, size: 18),
          label: Text(_guardando ? 'Registrando…' : 'Registrar cobro'),
          onPressed: (_guardando || _cargando) ? null : _registrar,
        ),
      ],
    );
  }
}
