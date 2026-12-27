import 'package:flutter/material.dart';

import '../../../../../core/models/habitacion_models.dart';
import '../../../../../core/models/hosteleria_models.dart';

class PrimeraTomaEstadoDropdown extends StatelessWidget {
  const PrimeraTomaEstadoDropdown({
    super.key,
    required this.valor,
    required this.onCambiado,
  });

  final String valor;
  final ValueChanged<String> onCambiado;

  @override
  Widget build(BuildContext context) {
    const opciones = <String>[
      EstadoHabitacion.libre,
      EstadoHabitacion.aseo,
      EstadoHabitacion.mantenimiento,
      'ocupada',
    ];
    return DropdownButton<String>(
      value: opciones.contains(valor) ? valor : EstadoHabitacion.libre,
      borderRadius: BorderRadius.circular(12),
      items: opciones
          .map((e) => DropdownMenuItem(
                value: e,
                child: Text(EstadoHabitacion.label(e)),
              ))
          .toList(),
      onChanged: (v) {
        if (v != null) onCambiado(v);
      },
    );
  }
}

class PrimeraTomaFechaField extends StatelessWidget {
  const PrimeraTomaFechaField({
    super.key,
    required this.label,
    required this.controller,
    required this.onSeleccionada,
  });

  final String label;
  final TextEditingController controller;
  final void Function(DateTime) onSeleccionada;

  void _abrirPicker(BuildContext context) {
    final ahora = DateTime.now();
    final inicial = DateTime.tryParse(controller.text)?.toLocal() ?? ahora;
    showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: DateTime(ahora.year - 5),
      lastDate: DateTime(ahora.year + 5),
    ).then((seleccionada) {
      if (seleccionada != null && context.mounted) {
        onSeleccionada(seleccionada);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        suffixIcon: IconButton(
          icon: const Icon(Icons.calendar_today),
          tooltip: 'Seleccionar fecha',
          onPressed: () => _abrirPicker(context),
        ),
      ),
      readOnly: true,
      onTap: () => _abrirPicker(context),
    );
  }
}

class PrimeraTomaSaldoControl extends StatelessWidget {
  const PrimeraTomaSaldoControl({
    super.key,
    required this.item,
    required this.montoCtrl,
    required this.onCambiado,
    this.montoFocus,
  });

  final AperturaInicialItem item;
  final TextEditingController montoCtrl;
  final void Function(TipoSaldoApertura, double) onCambiado;
  final FocusNode? montoFocus;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DropdownButton<TipoSaldoApertura>(
          value: item.tipoSaldo,
          borderRadius: BorderRadius.circular(12),
          items: TipoSaldoApertura.values
              .map((e) => DropdownMenuItem(
                    value: e,
                    child: Text(e.label),
                  ))
              .toList(),
          onChanged: (v) {
            if (v == null) return;
            final monto =
                v == TipoSaldoApertura.ninguno ? 0.0 : item.montoSaldo;
            if (v == TipoSaldoApertura.ninguno) montoCtrl.text = '0';
            onCambiado(v, monto);
          },
        ),
        if (item.tipoSaldo != TipoSaldoApertura.ninguno)
          SizedBox(
            width: 140,
            child: TextField(
              controller: montoCtrl,
              focusNode: montoFocus,
              decoration: const InputDecoration(
                labelText: 'Monto',
                prefixText: '\$ ',
                isDense: true,
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              ),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (v) {
                final m = double.tryParse(v.replaceAll(',', '.')) ?? 0;
                onCambiado(item.tipoSaldo, m);
              },
            ),
          ),
      ],
    );
  }
}
