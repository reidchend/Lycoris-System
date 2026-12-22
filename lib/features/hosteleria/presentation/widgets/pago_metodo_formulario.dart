import 'package:flutter/material.dart';

import '../../data/metodo_pago_models.dart';
import 'metodo_pago_visual.dart';

/// Formulario del método abierto en el panel de cobro.
///
/// El estado (monto escrito, moneda de entrada, datos del método) vive en el
/// padre: este widget pinta y delega los cambios por callback.
class PagoMetodoFormulario extends StatelessWidget {
  const PagoMetodoFormulario({
    super.key,
    required this.metodo,
    required this.tasa,
    required this.entradaBs,
    required this.montoCtrl,
    required this.error,
    required this.controlDato,
    required this.onCerrar,
    required this.onCambiarEntrada,
    required this.onAgregar,
    required this.focusNodeMonto,
    required this.focusNodeDato,
    this.focusNodeAgregar,
  });

  final MetodoPago metodo;

  /// Tasa Bs por dólar (0 si no está configurada).
  final double tasa;
  final bool entradaBs;
  final TextEditingController montoCtrl;
  final String error;

  /// Controller del dato adicional de un requisito del método.
  final TextEditingController Function(String requisito) controlDato;
  final VoidCallback onCerrar;
  final ValueChanged<bool> onCambiarEntrada;
  final VoidCallback onAgregar;

  /// Nodos de foco explícitos. El orden de Enter no debe depender de cómo el
  /// `Wrap` acomoda visualmente los campos en dos columnas: se pide uno por uno.
  final FocusNode focusNodeMonto;
  final FocusNode Function(String requisito) focusNodeDato;

  /// Foco del botón "Agregar cobro". Al terminar el último campo con Enter el
  /// foco se mueve aquí, para que un nuevo Enter confirme el cobro.
  final FocusNode? focusNodeAgregar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = MetodoPagoVisual.color(metodo.codigo);
    final camposDatos =
        metodo.requisitos.where(MetodoPagoRequisito.esDato).toList();
    final hayCamposDatos = camposDatos.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: color.withValues(alpha: 0.16),
                child: Icon(
                  MetodoPagoVisual.icono(metodo.codigo),
                  size: 17,
                  color: color,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cobrar con ${metodo.nombre}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      MetodoPagoVisual.descripcion(metodo.codigo),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Cerrar formulario',
                visualDensity: VisualDensity.compact,
                onPressed: onCerrar,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (metodo.esBs) ...[
            Row(
              children: [
                SegmentedButton<bool>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(value: true, label: Text('Bs')),
                    ButtonSegment(value: false, label: Text(r'$')),
                  ],
                  selected: {entradaBs},
                  onSelectionChanged: (v) => onCambiarEntrada(v.first),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    entradaBs
                        ? 'Escriba el monto en bolívares'
                        : 'Escriba el monto en dólares',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: montoCtrl,
            focusNode: focusNodeMonto,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction:
                hayCamposDatos ? TextInputAction.next : TextInputAction.done,
            decoration: InputDecoration(
              labelText: 'Monto recibido',
              hintText: '0.00',
              prefixText: metodo.esBs && entradaBs ? 'Bs ' : r'$ ',
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) {
              if (hayCamposDatos) {
                _enfocarSiguiente(context, camposDatos, 0);
              } else {
                _enfocarAgregar(context);
              }
            },
          ),
          // Los campos de datos se acomodan en dos columnas cuando hay
          // ancho disponible, para reducir el scroll vertical del modal.
          LayoutBuilder(
            builder: (context, constraints) {
              final ancho = constraints.maxWidth;
              final anchoCampo = ancho >= 480 ? (ancho - 10) / 2 : ancho;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: List.generate(camposDatos.length, (i) {
                  final requisito = camposDatos[i];
                  return SizedBox(
                    width: anchoCampo,
                    child: TextField(
                      controller: controlDato(requisito),
                      focusNode: focusNodeDato(requisito),
                      keyboardType: _teclado(requisito),
                      maxLength:
                          requisito == MetodoPagoRequisito.ultimosDigitos
                              ? 4
                              : null,
                      textInputAction: i == camposDatos.length - 1
                          ? TextInputAction.done
                          : TextInputAction.next,
                      onSubmitted: (_) =>
                          _enfocarSiguiente(context, camposDatos, i + 1),
                      decoration: InputDecoration(
                        labelText: MetodoPagoRequisito.etiqueta(requisito),
                        border: const OutlineInputBorder(),
                        counterText: '',
                        helperText: MetodoPagoRequisito.esOpcional(requisito)
                            ? 'Opcional'
                            : null,
                      ),
                    ),
                  );
                }),
              );
            },
          ),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 8),
            SelectableText(
              error,
              style: TextStyle(color: scheme.error, fontSize: 12),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: onCerrar,
                child: const Text('Cancelar'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                focusNode: focusNodeAgregar,
                onPressed: metodo.esBs && tasa <= 0 ? null : onAgregar,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Agregar cobro'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Enter avanza por los requisitos en el orden declarado por el método y,
  /// al terminar, lleva el foco al botón de confirmación.
  void _enfocarSiguiente(
    BuildContext context,
    List<String> campos,
    int indice,
  ) {
    if (indice >= campos.length) {
      _enfocarAgregar(context);
      return;
    }
    FocusScope.of(context).requestFocus(focusNodeDato(campos[indice]));
  }

  /// Si no se entregó un nodo de foco (usos aislados), ejecuta la acción.
  void _enfocarAgregar(BuildContext context) {
    final foco = focusNodeAgregar;
    if (foco == null) {
      onAgregar();
      return;
    }
    FocusScope.of(context).requestFocus(foco);
  }

  TextInputType _teclado(String requisito) => switch (requisito) {
        MetodoPagoRequisito.telefono ||
        MetodoPagoRequisito.ultimosDigitos ||
        MetodoPagoRequisito.cedula =>
          TextInputType.number,
        MetodoPagoRequisito.correo => TextInputType.emailAddress,
        _ => TextInputType.text,
      };
}
