import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/pos_providers.dart';

/// Link de WhatsApp usado por la opción "Otros métodos de pago" del menú web.
class ConfigOtrosPagosTab extends ConsumerStatefulWidget {
  const ConfigOtrosPagosTab({super.key});

  @override
  ConsumerState<ConfigOtrosPagosTab> createState() => _ConfigOtrosPagosTabState();
}

class _ConfigOtrosPagosTabState extends ConsumerState<ConfigOtrosPagosTab> {
  static const _key = 'menu_otros_pagos_whatsapp';
  final _ctrl = TextEditingController();
  bool _cargando = true;
  bool _guardando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final repo = ref.read(posRepoProvider);
    if (repo == null) {
      if (mounted) setState(() => _cargando = false);
      return;
    }
    try {
      final raw = await repo.getSetting(_key);
      if (mounted) {
        _ctrl.text = raw ?? '';
        setState(() => _cargando = false);
      }
    } catch (_) {
      if (mounted) setState(() => _cargando = false);
    }
  }

  String? _normalizar(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(s)) {
      final u = Uri.tryParse(s);
      if (u == null || !['http', 'https'].contains(u.scheme)) return null;
      final host = u.host.toLowerCase();
      if (host != 'wa.me' &&
          host != 'api.whatsapp.com' &&
          !host.endsWith('.whatsapp.com')) return null;
      final base = u.replace(query: '', fragment: '').toString();
      return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    }
    final digits = s.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 8 || digits.length > 18) return null;
    return 'https://wa.me/$digits';
  }

  Future<void> _guardar() async {
    final repo = ref.read(posRepoProvider);
    if (repo == null) return;
    final normalizado = _normalizar(_ctrl.text);
    if (normalizado == null) {
      setState(() => _error = 'Ingresa un link de WhatsApp válido (https://wa.me/58...) o un teléfono.');
      return;
    }
    setState(() { _guardando = true; _error = null; });
    try {
      await repo.setSetting(_key, normalizado);
      if (!mounted) return;
      setState(() { _ctrl.text = normalizado; _guardando = false; });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(normalizado.isEmpty
            ? 'Opción "Otros métodos de pago" deshabilitada.'
            : 'Enlace de WhatsApp guardado.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_cargando) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Otros métodos de pago (WhatsApp)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: scheme.onSurface),
              ),
            ),
            FilledButton.icon(
              onPressed: _guardando ? null : _guardar,
              icon: _guardando
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined, size: 18),
              label: const Text('Guardar'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Habilita en el menú web la opción "Otros métodos de pago". Al elegirla, '
          'el cliente abre un chat de WhatsApp con este contacto y se le prearma un '
          'mensaje con el número de pedido web, su nombre y su habitación o mesa para '
          'indicar si cancelará con saldo a favor o dejará cuenta pendiente en la habitación.',
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _ctrl,
          decoration: const InputDecoration(
            labelText: 'Enlace o teléfono de WhatsApp del restaurante',
            hintText: 'https://wa.me/584142345678',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
          onChanged: (_) { if (_error != null) setState(() => _error = null); },
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: TextStyle(fontSize: 12, color: scheme.error)),
          ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.chat_outlined, color: scheme.primary),
                    const SizedBox(width: 8),
                    Text('Mensaje que recibirá el restaurante',
                        style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurface)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Hola, soy <nombre>. Acabo de enviar el pedido web #<n>.\n'
                  'Total: \$<monto>\n'
                  'Ubicación: Habitación / Mesa <n>\n\n'
                  'Quisiera indicar cómo cancelar:\n'
                  '1) Usar saldo a favor que tengo en la habitación.\n'
                  '2) Dejarlo como cuenta pendiente (deuda) en la habitación para pagar después.\n'
                  '3) Otro método de pago.',
                  style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant, height: 1.5),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Deja el campo vacío y guarda para ocultar esta opción del menú web.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
