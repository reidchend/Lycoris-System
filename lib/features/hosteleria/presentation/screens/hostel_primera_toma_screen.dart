import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/hosteleria_providers.dart';
import '../../data/hostel_session.dart';
import '../widgets/primera_toma/primera_toma_bloqueada.dart';
import '../widgets/primera_toma/primera_toma_fila.dart';
import '../widgets/primera_toma/primera_toma_resumen.dart';

final _primeraTomaItemsProvider =
    FutureProvider.autoDispose<List<AperturaInicialItem>>((ref) async {
  final repo = ref.watch(hosteleriaRepoProvider);
  if (repo == null) return const <AperturaInicialItem>[];
  return repo.getAperturaInicial();
});

class HostelPrimeraTomaScreen extends ConsumerStatefulWidget {
  const HostelPrimeraTomaScreen({super.key});

  @override
  ConsumerState<HostelPrimeraTomaScreen> createState() =>
      _HostelPrimeraTomaScreenState();
}

class _HostelPrimeraTomaScreenState
    extends ConsumerState<HostelPrimeraTomaScreen> {
  bool _guardando = false;
  bool _inicializado = false;
  String? _error;
  String _filtro = 'todas';
  final TextEditingController _busquedaCtrl = TextEditingController();

  late List<AperturaInicialItem> _items = const <AperturaInicialItem>[];

  @override
  void dispose() {
    _busquedaCtrl.dispose();
    super.dispose();
  }

  void _setError(String? e) => setState(() => _error = e);

  void _actualizarItem(int index, AperturaInicialItem siguiente) {
    setState(() => _items[index] = siguiente);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sesion = ref.watch(hostelSessionProvider);
    final usuario = sesion?.usuario;
    final esAdmin = usuario?.esAdmin ?? false;
    final itemsAsync = ref.watch(_primeraTomaItemsProvider);

    if (itemsAsync case AsyncData(:final value) when !_inicializado) {
      _items = List<AperturaInicialItem>.from(value);
      _inicializado = true;
    }

    final visibles = _items.where((item) {
      if (_filtro != 'todas' && item.estadoOperativo != _filtro) return false;
      final q = _busquedaCtrl.text.trim().toLowerCase();
      if (q.isEmpty) return true;
      return item.numero.toLowerCase().contains(q) ||
          (item.tipo ?? '').toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Primera toma del sistema'),
        centerTitle: false,
        bottom: _guardando
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: itemsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, size: 56, color: scheme.error),
                const SizedBox(height: 12),
                SelectableText('Error cargando habitaciones: $e'),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => ref.invalidate(_primeraTomaItemsProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
              ],
            ),
          ),
        ),
        data: (_) {
          if (!esAdmin) {
            return PrimeraTomaBloqueada(
              usuario: usuario,
              onCambiarUsuario: () => Navigator.of(context).pop(),
            );
          }
          return ListView(
            children: [
              if (_error != null) _bannerError(context),
              PrimeraTomaResumen(
                items: _items,
                filtro: _filtro,
                busqueda: _busquedaCtrl.text,
                onFiltro: (f) => setState(() => _filtro = f),
                onBusqueda: (_) => setState(() {}),
              ),
              if (visibles.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      _items.isEmpty
                          ? 'No hay habitaciones activas para cargar.'
                          : 'Ninguna habitación coincide con el filtro.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ),
              ...visibles.asMap().entries.map((entry) {
                final item = entry.value;
                final index = _items.indexOf(item);
                return PrimeraTomaFila(
                  key: ValueKey(item.habitacionId),
                  item: item,
                  onCambio: (siguiente) => _actualizarItem(index, siguiente),
                );
              }),
              const SizedBox(height: 16),
            ],
          );
        },
      ),
      bottomNavigationBar: esAdmin ? _barraGuardar(context) : null,
    );
  }

  Widget _bannerError(BuildContext context) {
    final color = appColor(context, 'error');
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      color: color.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: SelectableText(
                _error!,
                style: TextStyle(color: color, fontSize: 13),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              color: color,
              tooltip: 'Cerrar',
              onPressed: () => _setError(null),
            ),
          ],
        ),
      ),
    );
  }

  Widget _barraGuardar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ocupadas = _items.where((i) => i.estadoOperativo == 'ocupada').length;
    return Material(
      elevation: 4,
      color: scheme.surface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$ocupadas ocupadas · ${_items.length} habitaciones',
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _guardando || _items.isEmpty ? null : _guardar,
                  icon: _guardando
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_guardando
                      ? 'Guardando...'
                      : 'Guardar primera toma del sistema'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _guardar() async {
    final context = this.context;
    final usuario = ref.read(hostelSessionProvider)?.usuario;
    if (usuario == null) {
      _setError('No hay sesión iniciada.');
      return;
    }
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) {
      _setError('Base de datos no disponible. Intente reconectar.');
      return;
    }

    for (final item in _items) {
      if (item.estadoOperativo == 'ocupada') {
        if ((item.huespedReferencia ?? '').trim().isEmpty) {
          _setError(
              'La habitación ${item.numero} está ocupada sin nombre de referencia.');
          return;
        }
        if (item.fechaEntrada == null) {
          _setError(
              'La habitación ${item.numero} está ocupada sin fecha de entrada.');
          return;
        }
        if (item.fechaSalida != null &&
            item.fechaSalida!.isBefore(item.fechaEntrada!)) {
          _setError(
              'La habitación ${item.numero} tiene salida anterior a la entrada.');
          return;
        }
      }
      if (item.tipoSaldo != TipoSaldoApertura.ninguno && item.montoSaldo <= 0) {
        _setError('La habitación ${item.numero} tiene saldo sin monto.');
        return;
      }
    }

    setState(() {
      _guardando = true;
      _error = null;
    });

    try {
      await repo.guardarAperturaInicial(_items, usuario.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Primera toma del sistema guardada correctamente.'),
          backgroundColor: appColor(context, 'success'),
        ),
      );
      _inicializado = false;
      ref.invalidate(_primeraTomaItemsProvider);
      ref.invalidate(hostelEstadoProvider);
      if (mounted) setState(() => _guardando = false);
    } catch (e) {
      if (!context.mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo guardar: $e';
      });
    }
  }
}
