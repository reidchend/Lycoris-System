/// Sección de cobro anticipado de una reserva ("dejar reserva paga").
///
/// Permite que el cliente pague ahora la reserva completa, un abono parcial o
/// use su saldo a favor. El cobro entra a la caja del turno activo y queda
/// marcado como `notaOrigenAnticipoReserva` para que, al hacer check-in, solo
/// se cobre la diferencia (y al anular el check-in el anticipo se conserve).
library;

import 'package:flutter/material.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../dialogs/tasa_cambio_dialog.dart';
import 'checkin_seccion_ui.dart';
import 'pago_multi_form.dart';

/// Selección actual del usuario en [ReservaPagoAnticipadoSeccion].
class AnticipoReservaSeleccion {
  const AnticipoReservaSeleccion({
    required this.activo,
    required this.lineas,
    required this.usarSaldoFavor,
    required this.favorDisponible,
  });

  final bool activo;
  final List<LineaPago> lineas;
  final bool usarSaldoFavor;
  final double favorDisponible;

  double get totalLineas =>
      lineas.fold<double>(0, (sum, l) => sum + l.montoUsd);

  bool get tieneCobro =>
      totalLineas > 0.005 || (usarSaldoFavor && favorDisponible > 0.005);

  /// Construye el [PagoCheckin] listo para `registrarAbonoReserva` o
  /// `crearEstancia` (sin tocar deudas de otras estancias).
  PagoCheckin? construirPago({String? notaOrigen}) {
    if (!activo || !tieneCobro) return null;
    return PagoCheckin(
      metodo: lineas.isNotEmpty ? lineas.first.metodo : MetodoPago.efectivo,
      montoRecibido: totalLineas,
      usarSaldoFavor: usarSaldoFavor && favorDisponible > 0.005,
      cuentaIds: const [],
      pagarDeudasAnteriores: false,
      lineas: lineas,
      notaOrigen: notaOrigen,
    );
  }
}

class ReservaPagoAnticipadoSeccion extends StatefulWidget {
  const ReservaPagoAnticipadoSeccion({
    super.key,
    required this.repo,
    required this.total,
    this.titularId,
    this.mostrarCheckbox = true,
    this.activoInicial = false,
    this.titulo = 'Dejar reserva paga',
    this.descripcion =
        'El cliente puede pagar ahora la reserva completa o dejar un abono; '
            'al ingresar solo se cobrará la diferencia.',
    this.onChanged,
  });

  final HosteleriaRepository repo;

  /// Importe de habitación (más colchón si aplica) que se toma como referencia
  /// para el resumen del cobro.
  final double total;

  /// Huésped titular ya guardado, para ofrecer su saldo a favor disponible.
  final int? titularId;

  final bool mostrarCheckbox;
  final bool activoInicial;
  final String titulo;
  final String descripcion;
  final ValueChanged<AnticipoReservaSeleccion>? onChanged;

  @override
  State<ReservaPagoAnticipadoSeccion> createState() =>
      _ReservaPagoAnticipadoSeccionState();
}

class _ReservaPagoAnticipadoSeccionState
    extends State<ReservaPagoAnticipadoSeccion> {
  late bool _activo = widget.mostrarCheckbox ? widget.activoInicial : true;
  bool _cargando = false;
  String _error = '';
  List<MetodoPago> _metodos = const [MetodoPago.efectivoPorDefecto];
  double _tasa = 0;
  String _tasaActualizadaEn = '';
  double _favorDisponible = 0;
  bool _usarSaldoFavor = false;
  List<LineaPago> _lineas = const [];
  int _formVersion = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant ReservaPagoAnticipadoSeccion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.titularId != widget.titularId) {
      _lineas = const [];
      _formVersion++;
      _cargarFavor();
    }
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = '';
    });
    try {
      final metodos = await widget.repo.cuentas.metodosPago();
      final tasa = await widget.repo.cuentas.tasaCambio();
      final tasaFecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      var favor = 0.0;
      final titularId = widget.titularId;
      if (titularId != null) {
        favor = await _leerFavor(titularId);
      }
      if (!mounted) return;
      setState(() {
        _metodos = metodos.where((m) => m.activo).toList();
        if (_metodos.isEmpty) {
          _metodos = const [MetodoPago.efectivoPorDefecto];
        }
        _tasa = tasa;
        _tasaActualizadaEn = tasaFecha;
        _favorDisponible = favor;
        _cargando = false;
      });
      _emitir();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar los métodos de pago: $e';
      });
    }
  }

  Future<double> _leerFavor(int huespedId) async {
    try {
      final pendientes =
          await widget.repo.cuentas.pendientesPorHuesped(huespedId);
      return pendientes
          .where((c) => c.esFavor)
          .fold<double>(0.0, (sum, c) => sum + c.saldoPendiente);
    } catch (_) {
      return 0;
    }
  }

  Future<void> _cargarFavor() async {
    final titularId = widget.titularId;
    final favor = titularId == null ? 0.0 : await _leerFavor(titularId);
    if (!mounted || titularId != widget.titularId) return;
    setState(() {
      _favorDisponible = favor;
      if (favor <= 0.005) _usarSaldoFavor = false;
    });
    _emitir();
  }

  double get _credito {
    if (!_usarSaldoFavor) return 0;
    return _favorDisponible < widget.total ? _favorDisponible : widget.total;
  }

  void _emitir() {
    widget.onChanged?.call(
      AnticipoReservaSeleccion(
        activo: _activo,
        lineas: List<LineaPago>.unmodifiable(_lineas),
        usarSaldoFavor: _usarSaldoFavor,
        favorDisponible: _favorDisponible,
      ),
    );
  }

  Future<void> _editarTasa() async {
    final nueva = await showTasaCambioDialog(
      context,
      inicial: _tasa,
      actualizadaEn: _tasaActualizadaEn,
    );
    if (nueva == null || nueva <= 0 || !mounted) return;
    try {
      await widget.repo.cuentas.guardarTasaCambio(nueva);
      final fecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      if (!mounted) return;
      setState(() {
        _tasa = nueva;
        _tasaActualizadaEn = fecha;
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo guardar la tasa: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CheckinPanelSeccion(
      children: [
        if (widget.mostrarCheckbox)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _cargando
                ? null
                : () {
                    setState(() {
                      _activo = !_activo;
                      if (_activo) {
                        _formVersion++;
                      } else {
                        _lineas = const [];
                        _error = '';
                      }
                    });
                    _emitir();
                  },
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: _activo,
                  onChanged: _cargando
                      ? null
                      : (v) {
                          setState(() {
                            _activo = v ?? false;
                            if (_activo) {
                              _formVersion++;
                            } else {
                              _lineas = const [];
                              _error = '';
                            }
                          });
                          _emitir();
                        },
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.paid_outlined,
                                size: 18, color: scheme.primary),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                widget.titulo,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.descripcion,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Row(
            children: [
              Icon(Icons.paid_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.titulo,
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        if (_activo) ...[
          if (widget.mostrarCheckbox) const SizedBox(height: 8),
          if (!widget.mostrarCheckbox) ...[
            const SizedBox(height: 6),
            Text(
              widget.descripcion,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
          Text(
            'Se cobra ahora y entra en la caja del turno actual. Si paga de más, '
            'el exceso queda como saldo a favor del cliente.',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          if (_favorDisponible > 0.005) ...[
            const SizedBox(height: 4),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: _usarSaldoFavor,
              title: Text(
                'Usar saldo a favor disponible (${formatoMoneda(_favorDisponible)})',
                style: const TextStyle(fontSize: 13),
              ),
              onChanged: (v) {
                setState(() {
                  _usarSaldoFavor = v ?? false;
                });
                _emitir();
              },
            ),
          ],
          if (_cargando)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            PagoMultiForm(
              key: ValueKey('anticipo_form_${widget.titularId}_$_formVersion'),
              metodos: _metodos,
              total: widget.total,
              credito: _credito,
              tasa: _tasa,
              tasaActualizadaEn: _tasaActualizadaEn,
              onLineasChanged: (lineas) {
                setState(() {
                  _lineas = lineas;
                });
                _emitir();
              },
              onEditarTasa: _editarTasa,
              titulo: '¿Con qué método paga la reserva?',
              subtitulo:
                  'Puede agregar una o varias líneas (abono parcial o pago total).',
              mostrarLineasYResumen: true,
            ),
        ],
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 8),
          SelectableText(
            _error,
            style: TextStyle(color: scheme.error, fontSize: 12),
          ),
        ],
      ],
    );
  }
}
