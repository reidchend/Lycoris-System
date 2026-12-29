import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/vuelto_pago_models.dart';

/// Registro del vuelto entregado al cliente cuando cancela en divisas y
/// sobra efectivo (paso 2 del check-in).
///
/// El vuelto puede darse en divisas o en bolívares, desde el dinero de las
/// ventas o desde la caja chica. El vuelto en bolívares es una compra de
/// divisa y se marca como tal en el aviso de habitación vendida y en las
/// notas del pago.
class CheckinVueltoSeccion extends StatefulWidget {
  const CheckinVueltoSeccion({
    super.key,
    required this.divisasSugeridas,
    required this.tasa,
    required this.inicial,
    required this.onChanged,
  });

  /// Exceso sugerido (lo que sobra del cobro en divisas).
  final double divisasSugeridas;

  /// Tasa de cambio vigente para mostrar el equivalente en divisas del
  /// vuelto en bolívares.
  final double tasa;

  /// Estado previo (cuando el diálogo se reconstruye).
  final VueltoEntregado? inicial;

  final ValueChanged<VueltoEntregado?> onChanged;

  @override
  State<CheckinVueltoSeccion> createState() => _CheckinVueltoSeccionState();
}

class _CheckinVueltoSeccionState extends State<CheckinVueltoSeccion> {
  late bool _entregar = widget.inicial?.tieneVuelto ?? false;
  late final TextEditingController _divisasCtrl;
  late final TextEditingController _bsCtrl;
  late String _fuenteDivisas =
      widget.inicial?.fuenteDivisas ?? FuenteVuelto.cajaChica;
  late String _fuenteBs =
      widget.inicial?.fuenteBs ?? FuenteVuelto.cajaChica;
  late double _ultimaSugerida = widget.divisasSugeridas;

  @override
  void initState() {
    super.initState();
    _divisasCtrl = TextEditingController(
      text: _inicialDivisas(widget.inicial),
    );
    _bsCtrl = TextEditingController(
      text: _inicialBs(widget.inicial),
    );
    // Si la sección arranca con vuelto ya registrado, notifica el estado.
    if (_entregar) WidgetsBinding.instance.addPostFrameCallback((_) => _emitir());
  }

  @override
  void didUpdateWidget(covariant CheckinVueltoSeccion old) {
    super.didUpdateWidget(old);
    // La sugerencia cambió (el operador editó las líneas) y el campo aún
    // tenía el valor anterior sugerido: refrescar sin pisar lo escrito.
    if ((widget.divisasSugeridas - _ultimaSugerida).abs() > 0.005) {
      _ultimaSugerida = widget.divisasSugeridas;
      final previa = _divisasCtrl.text.trim();
      if (!_entregar || previa.isEmpty || previa == _fmt(old.divisasSugeridas)) {
        _divisasCtrl.text = _fmt(widget.divisasSugeridas);
      }
      if (_entregar) _emitir();
    }
  }

  @override
  void dispose() {
    _divisasCtrl.dispose();
    _bsCtrl.dispose();
    super.dispose();
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  static String _inicialDivisas(VueltoEntregado? v) =>
      v != null && v.divisasUsd > 0.005 ? _fmt(v.divisasUsd) : '';

  static String _inicialBs(VueltoEntregado? v) =>
      v != null && v.bolivaresBs > 0.005 ? _fmt(v.bolivaresBs) : '';

  double _num(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0;

  void _emitir() {
    if (!_entregar) {
      widget.onChanged(null);
      return;
    }
    widget.onChanged(VueltoEntregado(
      divisasUsd: _num(_divisasCtrl),
      fuenteDivisas: _fuenteDivisas,
      bolivaresBs: _num(_bsCtrl),
      fuenteBs: _fuenteBs,
      tasa: widget.tasa,
    ));
  }

  Widget _fuenteDropdown(String valor, ValueChanged<String> onCambio) {
    return DropdownButton<String>(
      value: valor,
      underline: const SizedBox.shrink(),
      style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface),
      items: const [
        DropdownMenuItem(value: FuenteVuelto.cajaChica, child: Text('Caja chica')),
        DropdownMenuItem(value: FuenteVuelto.ventas, child: Text('Ventas')),
      ],
      onChanged: (v) {
        if (v == null) return;
        setState(() => onCambio(v));
        _emitir();
      },
    );
  }

  InputDecoration _decor(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.payments_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Vuelto entregado',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'El cliente canceló en divisas y sobra efectivo '
              '(${_fmt(widget.divisasSugeridas)}\$). Registre cómo se entrega '
              'el vuelto; en bolívares se marca como compra de divisa.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            SwitchListTile(
              value: _entregar,
              onChanged: (v) {
                setState(() => _entregar = v);
                _emitir();
              },
              title: const Text('Se entregó vuelto al cliente'),
              contentPadding: EdgeInsets.zero,
            ),
            if (_entregar) ...[
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _divisasCtrl,
                      decoration: _decor('Vuelto en divisas (\$)'),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      onChanged: (_) => _emitir(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _fuenteDropdown(_fuenteDivisas, (v) => _fuenteDivisas = v),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _bsCtrl,
                      decoration:
                          _decor('Vuelto en bolívares entregado (Bs)'),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      onChanged: (_) => _emitir(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _fuenteDropdown(_fuenteBs, (v) => _fuenteBs = v),
                ],
              ),
              if (widget.tasa > 0) ...[
                const SizedBox(height: 6),
                Text(
                  'Tasa: ${widget.tasa.toStringAsFixed(2)} Bs/\$ · el vuelto '
                  'en Bs equivale a ${_fmt(_num(_bsCtrl) / widget.tasa)}\$ y '
                  'se registra como compra de divisa.',
                  style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
