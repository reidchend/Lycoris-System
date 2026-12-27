import 'package:flutter/material.dart';

import '../../../../../core/models/habitacion_models.dart';
import '../../../../../core/models/hosteleria_models.dart';
import '../../../../../core/theme/app_theme.dart';
import 'primera_toma_controles.dart';

String formatoFechaApertura(DateTime? f) => f == null
    ? ''
    : '${f.day.toString().padLeft(2, '0')}/'
        '${f.month.toString().padLeft(2, '0')}/'
        '${f.year}';

class PrimeraTomaFila extends StatefulWidget {
  const PrimeraTomaFila({
    super.key,
    required this.item,
    required this.onCambio,
  });

  final AperturaInicialItem item;
  final ValueChanged<AperturaInicialItem> onCambio;

  @override
  State<PrimeraTomaFila> createState() => _PrimeraTomaFilaState();
}

class _PrimeraTomaFilaState extends State<PrimeraTomaFila> {
  late final TextEditingController _nombreCtrl;
  late final TextEditingController _montoCtrl;
  late final FocusNode _montoFocus;
  late final TextEditingController _fechaEntradaCtrl;
  late final TextEditingController _fechaSalidaCtrl;

  @override
  void initState() {
    super.initState();
    _nombreCtrl = TextEditingController(text: widget.item.huespedReferencia);
    _montoFocus = FocusNode();
    _montoCtrl = TextEditingController(
      text: widget.item.montoSaldo == 0
          ? ''
          : widget.item.montoSaldo.toStringAsFixed(0),
    );
    _fechaEntradaCtrl = TextEditingController(
      text: formatoFechaApertura(widget.item.fechaEntrada),
    );
    _fechaSalidaCtrl = TextEditingController(
      text: formatoFechaApertura(widget.item.fechaSalida),
    );
  }

  @override
  void didUpdateWidget(PrimeraTomaFila oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.item.huespedReferencia != oldWidget.item.huespedReferencia &&
        _nombreCtrl.text != (widget.item.huespedReferencia ?? '')) {
      _nombreCtrl.text = widget.item.huespedReferencia ?? '';
    }
    if (widget.item.montoSaldo != oldWidget.item.montoSaldo &&
        !_montoFocus.hasFocus) {
      _montoCtrl.text = widget.item.montoSaldo == 0
          ? ''
          : widget.item.montoSaldo.toStringAsFixed(0);
    }
    if (widget.item.fechaEntrada != oldWidget.item.fechaEntrada) {
      _fechaEntradaCtrl.text = formatoFechaApertura(widget.item.fechaEntrada);
    }
    if (widget.item.fechaSalida != oldWidget.item.fechaSalida) {
      _fechaSalidaCtrl.text = formatoFechaApertura(widget.item.fechaSalida);
    }
  }

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _montoFocus.dispose();
    _montoCtrl.dispose();
    _fechaEntradaCtrl.dispose();
    _fechaSalidaCtrl.dispose();
    super.dispose();
  }

  bool get _ocupado => widget.item.estadoOperativo == 'ocupada';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colorEstado = _colorEstado(context, widget.item.estadoOperativo);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colorEstado.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(_iconoEstado(widget.item.estadoOperativo),
                      color: colorEstado),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Habitación ${widget.item.numero}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (widget.item.tipo != null &&
                          widget.item.tipo!.isNotEmpty)
                        Text(
                          widget.item.tipo!,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                PrimeraTomaEstadoDropdown(
                  valor: widget.item.estadoOperativo,
                  onCambiado: _cambiarEstado,
                ),
              ],
            ),
            const Divider(height: 20),
            if (_ocupado) ...[
              TextField(
                controller: _nombreCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nombre de referencia del huésped',
                  hintText: 'Ej. Juan Pérez',
                  prefixIcon: Icon(Icons.person_outline),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => widget.onCambio(
                  widget.item.copyWith(huespedReferencia: v),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PrimeraTomaFechaField(
                      label: 'Entrada',
                      controller: _fechaEntradaCtrl,
                      onSeleccionada: (d) => widget.onCambio(
                        widget.item.copyWith(fechaEntrada: d),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PrimeraTomaFechaField(
                      label: 'Salida',
                      controller: _fechaSalidaCtrl,
                      onSeleccionada: (d) => widget.onCambio(
                        widget.item.copyWith(fechaSalida: d),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            PrimeraTomaSaldoControl(
              item: widget.item,
              montoCtrl: _montoCtrl,
              montoFocus: _montoFocus,
              onCambiado: (tipo, monto) => widget.onCambio(widget.item.copyWith(
                tipoSaldo: tipo,
                montoSaldo: monto,
              )),
            ),
          ],
        ),
      ),
    );
  }

  void _cambiarEstado(String v) {
    var siguiente = widget.item.copyWith(estadoOperativo: v);
    if (v != 'ocupada') {
      siguiente = siguiente.copyWith(
        huespedReferencia: null,
        tipoSaldo: TipoSaldoApertura.ninguno,
        fechaEntrada: null,
        fechaSalida: null,
      );
      _nombreCtrl.clear();
      _montoCtrl.clear();
      _fechaEntradaCtrl.clear();
      _fechaSalidaCtrl.clear();
    } else if (widget.item.fechaEntrada == null) {
      final hoy = DateTime.now();
      final hoyTexto = formatoFechaApertura(hoy);
      siguiente = siguiente.copyWith(fechaEntrada: hoy);
      _fechaEntradaCtrl.text = hoyTexto;
      // No asignar fechaSalida aquí: el usuario debe elegirla explícitamente.
      // Si se pone texto en el control sin actualizar el item, al guardar se
      // usa la fecha de entrada por defecto y la salida se pierde.
    }
    widget.onCambio(siguiente);
  }
}

IconData _iconoEstado(String estado) => switch (estado) {
      'ocupada' => Icons.bed,
      EstadoHabitacion.aseo => Icons.cleaning_services_outlined,
      EstadoHabitacion.mantenimiento => Icons.build_outlined,
      _ => Icons.hotel_outlined,
    };

Color _colorEstado(BuildContext context, String estado) {
  final scheme = Theme.of(context).colorScheme;
  return switch (estado) {
    'ocupada' => appColor(context, 'success'),
    EstadoHabitacion.aseo => appColor(context, 'aseo'),
    EstadoHabitacion.mantenimiento => appColor(context, 'warning'),
    _ => scheme.primary,
  };
}
