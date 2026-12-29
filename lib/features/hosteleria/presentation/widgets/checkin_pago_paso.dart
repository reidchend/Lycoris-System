import 'package:flutter/material.dart';

import '../../../../core/models/habitacion_models.dart';
import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/metodo_pago_models.dart';
import '../../data/vuelto_pago_models.dart';
import 'checkin_seccion_ui.dart';
import 'checkin_estancias_anteriores_card.dart';
import 'checkin_vuelto_seccion.dart';
import 'pago_columnas.dart';
import 'pago_lineas_lista.dart';
import 'pago_multi_form.dart';
import 'pago_resumen_totales.dart';

/// Paso 2 del check-in: cobro con uno o varios métodos y resumen del total.
///
/// Compone el resumen de la habitación, el costo de la estancia, las deudas
/// de estancias anteriores y el formulario de pago multi-método.
///
/// La distribución visual es idéntica al modal `PagarCuentasDialog`: panel
/// izquierdo con deudas, líneas de cobro y totales; panel derecho solo con el
/// formulario de cobro (`mostrarLineasYResumen: false`).
class CheckinPagoPaso extends StatelessWidget {
  const CheckinPagoPaso({
    super.key,
    required this.habitacion,
    required this.modalidad,
    required this.noches,
    required this.costoEstanciaActual,
    required this.montoBase,
    required this.totalAPagar,
    required this.metodosPago,
    required this.creditoFavor,
    required this.tasaCambio,
    required this.tasaActualizadaEn,
    required this.error,
    required this.pendientesAnteriores,
    required this.deudasSeleccionadas,
    required this.usarSaldoFavor,
    required this.deudaAnteriorSeleccionada,
    required this.favorAnterior,
    required this.lineas,
    required this.onLineasChanged,
    required this.onEditarTasa,
    required this.onToggleDeuda,
    required this.onUsarSaldoFavorChanged,
    this.yaPagadoEstancia = 0,
    this.cargoColchon = 0,
    this.vuelto,
    this.onVueltoChanged,
  });

  final Habitacion? habitacion;
  final ModalidadEstancia modalidad;
  final int noches;
  final double costoEstanciaActual;
  final double montoBase;
  final double totalAPagar;
  final List<MetodoPago> metodosPago;
  final double creditoFavor;
  final double tasaCambio;
  final String tasaActualizadaEn;
  final String error;
  final List<CuentaItem> pendientesAnteriores;
  final Set<int> deudasSeleccionadas;
  final bool usarSaldoFavor;
  final double deudaAnteriorSeleccionada;
  final double favorAnterior;
  final List<LineaPago> lineas;
  final ValueChanged<List<LineaPago>> onLineasChanged;
  final VoidCallback onEditarTasa;
  final void Function(int cuentaId, bool? value) onToggleDeuda;
  final ValueChanged<bool> onUsarSaldoFavorChanged;

  /// Monto ya abonado/pagado de la habitación antes del check-in (anticipo de
  /// la reserva). Se descuenta de lo que falta cobrar ahora.
  final double yaPagadoEstancia;

  /// Cargo por colchón adicional incluido en [costoEstanciaActual].
  final double cargoColchon;

  /// Vuelto ya registrado (para reconstruir la sección sin perder datos).
  final VueltoEntregado? vuelto;

  /// Cuando no es null, muestra la sección de vuelto entregado si hubo
  /// cobro en divisas con exceso.
  final ValueChanged<VueltoEntregado?>? onVueltoChanged;

  double get _totalLineas =>
      lineas.fold<double>(0, (sum, linea) => sum + linea.montoUsd);

  double get _restante => montoBase - creditoFavor - _totalLineas;
  double get _sobra => _restante < 0 ? -_restante : 0;

  /// El vuelto aplica cuando se cobró en divisas y sobra efectivo.
  bool get _aplicaVuelto =>
      onVueltoChanged != null &&
      _sobra > 0.005 &&
      lineas.any((l) => l.metodo == MetodoPago.efectivo);

  /// Panel izquierdo: resumen de la habitación, costo de la estancia y
  /// selección de deudas de estancias anteriores con saldo a favor.
  Widget _panelIzquierda(BuildContext context, ColorScheme scheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (habitacion != null) ResumenHabitacionFila(habitacion: habitacion!),
        const SizedBox(height: 14),
        const SeccionTitulo(titulo: 'Pago de la habitación'),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(modalidad == ModalidadEstancia.noche
                          ? 'Costo de la estancia '
                              '($noches noche${noches == 1 ? '' : 's'})'
                          : 'Costo de la estancia'),
                    ),
                    Text(
                      formatoMoneda(costoEstanciaActual),
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                if (cargoColchon > 0.005) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Incluye colchón adicional',
                          style: TextStyle(
                              fontSize: 12, color: scheme.onSurfaceVariant)),
                      Text(formatoMoneda(cargoColchon),
                          style: TextStyle(
                              fontSize: 12, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ],
                if (yaPagadoEstancia > 0.005) ...[
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Ya pagado en reserva',
                          style: TextStyle(
                              color: Colors.green.shade700,
                              fontWeight: FontWeight.w600)),
                      Text(
                        '- ${formatoMoneda(yaPagadoEstancia)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.green.shade700,
                        ),
                      ),
                    ],
                  ),
                ],
                if ((montoBase - costoEstanciaActual).abs() > 0.005 ||
                    yaPagadoEstancia > 0.005) ...[
                  const SizedBox(height: 6),
                  const Divider(height: 1),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text('Total a pagar ahora',
                            style: TextStyle(color: scheme.onSurfaceVariant)),
                      ),
                      Text(
                        formatoMoneda(totalAPagar),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: scheme.primary),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        if (montoBase <= 0.005) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.green.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.green.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.check_circle,
                    color: Colors.green.shade700, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Reserva paga: la habitación ya está cancelada. Presione '
                    'Finalizar para ingresar sin cobrar de nuevo (o seleccione '
                    'deudas anteriores si desea cobrarlas ahora).',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Colors.green.shade900,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        EstanciasAnterioresCard(
          pendientes: pendientesAnteriores,
          seleccionadas: deudasSeleccionadas,
          usarSaldoFavor: usarSaldoFavor,
          deudaSeleccionada: deudaAnteriorSeleccionada,
          favorAnterior: favorAnterior,
          onToggleDeuda: onToggleDeuda,
          onUsarSaldoFavorChanged: onUsarSaldoFavorChanged,
        ),
        if (lineas.isNotEmpty) ...[
          const SizedBox(height: 12),
          PagoLineasLista(
            lineas: lineas,
            tasa: tasaCambio,
            onQuitar: (i) => onLineasChanged(
              [...lineas]..removeAt(i),
            ),
          ),
        ],
        const SizedBox(height: 12),
        PagoResumenTotales(
          total: montoBase,
          credito: creditoFavor,
          totalCobros: _totalLineas,
          restante: _restante,
          sobra: _sobra,
        ),
        if (_aplicaVuelto) ...[
          const SizedBox(height: 12),
          CheckinVueltoSeccion(
            divisasSugeridas: _sobra,
            tasa: tasaCambio,
            inicial: vuelto,
            onChanged: onVueltoChanged!,
          ),
        ],
      ],
    );
  }

  /// Panel derecho: formulario de cobro con uno o varios métodos, lista de
  /// cobros y resumen de totales.
  Widget _panelDerecho(BuildContext context, ColorScheme scheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PagoMultiForm(
          metodos: metodosPago,
          total: montoBase,
          credito: creditoFavor,
          tasa: tasaCambio,
          tasaActualizadaEn: tasaActualizadaEn,
          onLineasChanged: onLineasChanged,
          onEditarTasa: onEditarTasa,
          mostrarLineasYResumen: false,
        ),
        if (error.isNotEmpty) ...[
          const SizedBox(height: 10),
          SelectableText(error,
              style: TextStyle(color: scheme.error, fontSize: 12.5)),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PanelPagoDosColumnas(
      izquierda: _panelIzquierda(context, scheme),
      derecha: _panelDerecho(context, scheme),
    );
  }
}
