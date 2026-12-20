import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/formato_moneda.dart';
import '../../../../core/utils/snack_copiable.dart';
import '../../../hosteleria/data/hosteleria_providers.dart';
import '../../../hosteleria/data/cuenta_models.dart';
import '../../../hosteleria/data/hostel_cuentas_repository.dart';
import '../../../hosteleria/presentation/dialogs/pagar_cuenta_dialog.dart';
import '../../data/pos_comanda_models.dart';
import '../../data/pos_providers.dart';
import '../../data/pos_ventas_repository.dart';

/// Diálogo que muestra las cuentas pendientes (deudas no pagadas) de una
/// habitación de Hostelería, para que el mesonero del POS pueda:
/// - Ver el detalle de cada cuenta (monto, descripción, fecha)
/// - Ver la comanda de consumo original (si la cuenta vino de una comanda POS)
/// - Cobrar la cuenta desde el POS
/// - Devolver (reabrir) la comanda asociada si hay que modificar algo
class CuentasPendientesDialog extends ConsumerStatefulWidget {
  const CuentasPendientesDialog({
    super.key,
    required this.habitacionId,
    required this.habitacionNumero,
  });

  final int habitacionId;
  final String habitacionNumero;

  @override
  ConsumerState<CuentasPendientesDialog> createState() =>
      _CuentasPendientesDialogState();
}

class _CuentasPendientesDialogState
    extends ConsumerState<CuentasPendientesDialog> {
  List<CuentaPendienteResumen> _cuentas = [];
  bool _cargando = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = '';
    });
    try {
      final repo = ref.read(posVentasRepoProvider)!;
      final cuentas = await repo.getCuentasPendientesHabitacion(
        widget.habitacionId,
      );
      if (!mounted) return;
      setState(() {
        _cuentas = cuentas;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar las cuentas pendientes: $e';
      });
    }
  }

  /// Abre el diálogo de pago de Hostelería para saldar una cuenta pendiente.
  Future<void> _cobrarCuenta(CuentaPendienteResumen cuenta) async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) {
      mostrarSnackCopiable(
        context,
        'El módulo de cuentas de Hostelería no está disponible.',
        error: true,
      );
      return;
    }

    // Buscar el CuentaItem completo por ID para pasarlo al diálogo de pago
    final item = await _buscarCuentaItem(repo.cuentas, cuenta.cuentaId);
    if (item == null) {
      mostrarSnackCopiable(
        context,
        'No se pudo encontrar la cuenta #${cuenta.cuentaId}.',
        error: true,
      );
      return;
    }

    final ok = await showPagarCuentasDialog(
      context,
      repo: repo,
      cuentas: [item],
      resumen: null,
    );
    if (!ok || !mounted) return;

    // Refrescar tras el pago
    ref.invalidate(posVentasRepoProvider);
    ref.invalidate(habitacionesConCuentasPendientesProvider);
    if (mounted) setState(() {});
  }

  Future<CuentaItem?> _buscarCuentaItem(
    HostelCuentasRepository repo,
    int cuentaId,
  ) async {
    try {
      final items = await repo.listar();
      return items.firstWhereOrNull((c) => c.id == cuentaId);
    } catch (_) {
      return null;
    }
  }

  /// Muestra los ítems de la comanda POS asociada a esta cuenta.
  void _verComanda(CuentaPendienteResumen cuenta) {
    final comandaId = cuenta.comandaId;
    if (comandaId == null) {
      mostrarSnackCopiable(
        context,
        'Esta cuenta no se generó desde una comanda del POS.',
        error: true,
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (_) => _VerComandaDialog(
        comandaId: comandaId,
        repo: ref.read(posVentasRepoProvider)!,
      ),
    );
  }

  /// Reabre la comanda POS asociada para que se pueda modificar.
  Future<void> _devolverComanda(CuentaPendienteResumen cuenta) async {
    final comandaId = cuenta.comandaId;
    if (comandaId == null) {
      mostrarSnackCopiable(
        context,
        'Esta cuenta no tiene una comanda del POS asociada.',
        error: true,
      );
      return;
    }

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Devolver comanda'),
        content: Text(
          '¿Reabrir la comanda #$comandaId para modificarla? '
          'Esto deshará la cuenta pendiente y los productos volverán a estar '
          'disponibles para editar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reabrir'),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;

    try {
      final repo = ref.read(posVentasRepoProvider)!;
      await repo.reabrirComanda(comandaId);
      if (!mounted) return;

      // Marcar la deuda de hostelería como pagada (se regenerará al volver a dejarla como cuenta pendiente)
      final hostelRepo = ref.read(hosteleriaRepoProvider);
      if (hostelRepo != null) {
        try {
          await hostelRepo.cuentas.marcarPagada(cuenta.cuentaId);
        } catch (_) {
          // Si no se puede marcar pagada, al menos se deja para revisión manual
        }
      }

      ref.invalidate(posVentasRepoProvider);
      ref.invalidate(habitacionesConCuentasPendientesProvider);
      if (mounted) setState(() {});

      mostrarSnackCopiable(
        context,
        'Comanda reabierta. Puede modificarla desde la pantalla de la habitación.',
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      mostrarSnackCopiable(
        context,
        'Error al reabrir la comanda: $e',
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final contenido = _cargando
        ? const Center(child: CircularProgressIndicator())
        : _error.isNotEmpty
            ? _errorWidget(scheme)
            : _cuentas.isEmpty
                ? _vacioWidget()
                : _listaCuentasWidget(scheme);

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.hotel, color: Color(0xFF4FC3F7)),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Cuentas pendientes - Hab. ${widget.habitacionNumero}'),
          ),
        ],
      ),
      content: SizedBox(
        width: 600,
        child: contenido,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }

  Widget _errorWidget(ColorScheme scheme) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline,
                size: 48, color: Colors.redAccent),
            const SizedBox(height: 12),
            Text(_error,
                style: TextStyle(
                    color: scheme.error, fontSize: 13),
                textAlign: TextAlign.center),
          ],
        ),
      );

  Widget _vacioWidget() => const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline,
                size: 48, color: Colors.green),
            SizedBox(height: 12),
            Text('No hay cuentas pendientes para esta habitación.',
                style: TextStyle(fontSize: 14)),
          ],
        ),
      );

  Widget _listaCuentasWidget(ColorScheme scheme) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_cuentas.length} cuenta${_cuentas.length > 1 ? 's' : ''} pendiente${_cuentas.length > 1 ? 's' : ''}',
            style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          ..._cuentas.map((c) => _CuentaPendienteTile(
            cuenta: c,
            onCobrar: _cobrarCuenta,
            onVerComanda: _verComanda,
            onDevolverComanda: _devolverComanda,
          )),
        ],
      );
}

/// Tarjeta individual de una cuenta pendiente con sus acciones.
class _CuentaPendienteTile extends StatelessWidget {
  const _CuentaPendienteTile({
    required this.cuenta,
    required this.onCobrar,
    required this.onVerComanda,
    required this.onDevolverComanda,
  });

  final CuentaPendienteResumen cuenta;
  final ValueChanged<CuentaPendienteResumen> onCobrar;
  final ValueChanged<CuentaPendienteResumen> onVerComanda;
  final ValueChanged<CuentaPendienteResumen> onDevolverComanda;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final esDeComandaPos = cuenta.comandaId != null;

    final botones = <Widget>[
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () => onCobrar(cuenta),
          icon: const Icon(Icons.payments_outlined, size: 16),
          label: const Text('Cobrar'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF4CAF50),
          ),
        ),
      ),
    ];
    if (esDeComandaPos) {
      botones.addAll([
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => onVerComanda(cuenta),
            icon: const Icon(Icons.receipt_long_outlined, size: 16),
            label: const Text('Ver comanda'),
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => onDevolverComanda(cuenta),
            icon: const Icon(Icons.undo, size: 16),
            label: const Text('Devolver'),
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.error,
            ),
          ),
        ),
      ]);
    } else {
      botones.addAll([
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => onDevolverComanda(cuenta),
            icon: const Icon(Icons.remove_circle_outline, size: 16),
            label: const Text('Quitar'),
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.error,
            ),
          ),
        ),
      ]);
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cuenta.descripcion,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.person, size: 14),
                          const SizedBox(width: 4),
                          Text(
                            cuenta.huespedNombre,
                            style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                      if (cuenta.creadoEn != null) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            const Icon(Icons.access_time, size: 14),
                            const SizedBox(width: 4),
                            Text(
                              '${cuenta.creadoEn!.day.toString().padLeft(2, '0')}/${cuenta.creadoEn!.month.toString().padLeft(2, '0')} ${cuenta.creadoEn!.hour.toString().padLeft(2, '0')}:${cuenta.creadoEn!.minute.toString().padLeft(2, '0')}',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatoMoneda(cuenta.montoPendiente),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Colors.redAccent,
                      ),
                    ),
                    if (esDeComandaPos)
                      Text('Comanda #${cuenta.comandaId}',
                          style: TextStyle(
                              fontSize: 10,
                              color: scheme.onSurfaceVariant)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(children: botones),
          ],
        ),
      ),
    );
  }
}

/// Diálogo para ver los ítems de una comanda POS asociada a una cuenta pendiente.
class _VerComandaDialog extends ConsumerStatefulWidget {
  const _VerComandaDialog({
    required this.comandaId,
    required this.repo,
  });

  final int comandaId;
  final PosVentasRepository repo;

  @override
  ConsumerState<_VerComandaDialog> createState() => _VerComandaDialogState();
}

class _VerComandaDialogState extends ConsumerState<_VerComandaDialog> {
  List<ComandaItem> _items = [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final comanda = await widget.repo.getComanda(widget.comandaId);
    if (!mounted) return;
    setState(() {
      _items = comanda != null
          ? ComandaItem.listFromJson(comanda.itemsJson)
          : const [];
      _cargando = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final total = _items.fold<double>(0, (s, i) => s + i.subtotal);

    return AlertDialog(
      title: Text('Comanda #${widget.comandaId}'),
      content: SizedBox(
        width: 500,
        child: _cargando
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  if (_items.isEmpty)
                    const Text('Sin ítems registrados.',
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey)),
                  ..._items.map((i) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${i.cantidad}x ${i.nombre}',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        Text(
                          '\$${i.subtotal.toStringAsFixed(2)}',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  )),
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        '\$${total.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

/// Extensión para obtener el primer elemento que cumpla una condición o null.
extension _FirstWhereOrNull<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final e in this) {
      if (test(e)) return e;
    }
    return null;
  }
}
