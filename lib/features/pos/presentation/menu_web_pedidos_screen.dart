import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/menu_web_models.dart';
import '../data/pos_providers.dart';
import '../data/pos_session.dart';
import '../../whatsapp/data/whatsapp_providers.dart';
import '../../hosteleria/data/hosteleria_providers.dart';
import 'widgets/pos_top_bar.dart';

class MenuWebPedidosScreen extends ConsumerWidget {
  const MenuWebPedidosScreen({
    super.key,
    required this.sesion,
    this.onBack,
    this.onLogout,
  });

  final PosSesionActiva sesion;
  final VoidCallback? onBack;
  final VoidCallback? onLogout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(menuWebPedidosProvider);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Column(
        children: [
          PosTopBar(
            usuario: sesion.usuario,
            titulo: 'Pedidos web',
            onBack: onBack,
            onLogout: onLogout,
            actions: [
              IconButton(
                tooltip: 'Actualizar',
                onPressed: () {
                  ref.invalidate(menuWebPedidosProvider);
                  ref.invalidate(menuWebNuevosCountProvider);
                },
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (!sesion.tieneTurno)
            Material(
              color: scheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: scheme.onTertiaryContainer, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Sin turno abierto: puedes revisar pedidos, pero no aceptarlos (aceptar crea comanda en el turno actual).',
                        style: TextStyle(color: scheme.onTertiaryContainer, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Error cargando pedidos: $e', style: TextStyle(color: scheme.error)),
                ),
              ),
              data: (pedidos) {
                if (pedidos.isEmpty) {
                  return Center(
                    child: Text('No hay pedidos web todavía.', style: TextStyle(color: scheme.onSurfaceVariant)),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: pedidos.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => _PedidoCard(pedido: pedidos[i], sesion: sesion),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PedidoCard extends ConsumerWidget {
  const _PedidoCard({required this.pedido, required this.sesion});
  final MenuPedidoWeb pedido;
  final PosSesionActiva sesion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final p = pedido;
    final nuevo = p.esNuevo;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: nuevo ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '#${p.id} · ${p.estadoLabel}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: nuevo ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _chip(context, p.metodoPagoLabel),
                const SizedBox(width: 6),
                _chip(context, 'Pago: ${p.pagoEstadoLabel}',
                    color: p.pagoEstado == 'confirmado'
                        ? scheme.primaryContainer
                        : p.pagoEstado == 'reportado'
                            ? scheme.tertiaryContainer
                            : null),
                const Spacer(),
                Text('\$${p.totalUsd.toStringAsFixed(2)}',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: scheme.primary)),
              ],
            ),
            const SizedBox(height: 8),
            Text('${p.origenLabel} · ${p.clienteNombre} · ${p.clienteTelefono}',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (p.nota != null && p.nota!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Nota: ${p.nota}', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
              ),
            const SizedBox(height: 6),
            ...p.items.take(6).map((it) {
              final nombre = (it['nombre'] ?? '').toString();
              final cant = (it['cantidad'] as num?)?.toInt() ?? 1;
              final cont = (it['contornos'] as List?) ?? const [];
              final contTxt = cont.map((c) => (c as Map)['nombre']).whereType<String>().join(', ');
              return Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text('• ${cant}x $nombre${contTxt.isNotEmpty ? " ($contTxt)" : ""}',
                    style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
              );
            }),
            if (p.items.length > 6)
              Text('… y ${p.items.length - 6} más', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            if (p.pagoRef != null && p.pagoRef!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Ref. pago: ${p.pagoRef}', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (p.esNuevo)
                  FilledButton.icon(
                    onPressed: sesion.tieneTurno ? () => _aceptar(context, ref) : null,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Aceptar (crear comanda)'),
                  ),
                if (p.esNuevo)
                  OutlinedButton.icon(
                    onPressed: () => _rechazar(context, ref),
                    icon: Icon(Icons.close, size: 18, color: scheme.error),
                    label: Text('Rechazar', style: TextStyle(color: scheme.error)),
                  ),
                if (p.estado == 'aceptado' && p.metodoPago == 'pago_movil' && p.pagoEstado != 'confirmado')
                  OutlinedButton.icon(
                    onPressed: () => _confirmarPago(context, ref),
                    icon: const Icon(Icons.verified_outlined, size: 18),
                    label: const Text('Confirmar pago'),
                  ),
              ],
            ),
            if (p.comandaId != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Comanda POS: #${p.comandaId}', style: TextStyle(fontSize: 12, color: scheme.primary, fontWeight: FontWeight.w600)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, String text, {Color? color}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color ?? scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
    );
  }

  Future<void> _confirmarPago(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(menuWebRepoProvider);
    if (repo == null) return;
    await repo.confirmarPago(pedido.id);
    ref.invalidate(menuWebPedidosProvider);
    ref.invalidate(menuWebNuevosCountProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pago confirmado.')));
    }
  }

  Future<void> _rechazar(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(menuWebRepoProvider);
    if (repo == null) return;
    await repo.rechazar(pedido.id);
    ref.invalidate(menuWebPedidosProvider);
    ref.invalidate(menuWebNuevosCountProvider);
  }

  Future<void> _aceptar(BuildContext context, WidgetRef ref) async {
    if (!sesion.tieneTurno) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Abre un turno para aceptar pedidos (se crea comanda).')));
      return;
    }
    final repo = ref.read(menuWebRepoProvider);
    final ventas = ref.read(posVentaRepoUnifiedProvider);
    if (repo == null || ventas == null) return;
    try {
      final items = pedido.items.map((e) => Map<String, dynamic>.from(e)).toList();
      final comandaId = await ventas.guardarComanda(
        sesionId: sesion.sesionId,
        items: items,
        total: pedido.totalUsd,
        mesaId: pedido.mesaId,
        habitacionId: pedido.habitacionId,
        usuarioId: sesion.usuario.id,
        habitaciones: 'WEB #${pedido.id} · ${pedido.clienteNombre}',
      );
      await repo.aceptar(pedido.id, comandaId: comandaId > 0 ? comandaId : null);
      ref.invalidate(menuWebPedidosProvider);
      ref.invalidate(menuWebNuevosCountProvider);
      ref.invalidate(comandasActivasProvider);
      ref.invalidate(comandasAbiertasProvider);
      ref.invalidate(mesasOcupadasProvider);
      // Invalidar proveedores de Hostelería si la comanda tiene habitación
      if (pedido.habitacionId != null) {
        ref.invalidate(hostelComandasPosProvider);
        ref.invalidate(hostelEstadoProvider);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Pedido aceptado. Comanda #$comandaId creada.')));
      }

      // Notificar por WhatsApp al mismo grupo de cierres del POS (reportes)
      final waRepo = ref.read(whatsappRepoProvider);
      if (waRepo != null) {
        final origenLabel = pedido.origenLabel;
        final metodoLabel = pedido.metodoPagoLabel;
        final msg =
            '🛒 *Pedido web aceptado*\n'
            '📋 Pedido #${pedido.id}\n'
            '👤 ${pedido.clienteNombre}\n'
            '📱 ${pedido.clienteTelefono}\n'
            '💰 \${pedido.totalUsd.toStringAsFixed(2)} USD\n'
            '📍 $origenLabel\n'
            '💳 ${metodoLabel} (${pedido.pagoEstadoLabel})\n'
            '${pedido.nota != null && pedido.nota!.isNotEmpty ? '📝 ${pedido.nota}\\n' : ''}'
            '_Lycoris POS_';
        try {
          await waRepo.enviarReporteSimple(msg);
        } catch (_) {
          // El repositorio ya encola para reintentar si falla
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo aceptar: $e')));
      }
    }
  }
}
