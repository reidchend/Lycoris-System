import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/pos_providers.dart';

class ConfigPagoMovilTab extends ConsumerStatefulWidget {
  const ConfigPagoMovilTab({super.key});

  @override
  ConsumerState<ConfigPagoMovilTab> createState() => _ConfigPagoMovilTabState();
}

class _ConfigPagoMovilTabState extends ConsumerState<ConfigPagoMovilTab> {
  static const _key = 'menu_pago_movil_cuentas';
  List<Map<String, String>> _cuentas = [];
  bool _cargando = true;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final repo = ref.read(posRepoProvider);
    if (repo == null) {
      if (mounted) setState(() => _cargando = false);
      return;
    }
    try {
      final raw = await repo.getSetting(_key);
      final list = _parse(raw);
      if (mounted) setState(() { _cuentas = list; _cargando = false; });
    } catch (_) {
      if (mounted) setState(() => _cargando = false);
    }
  }

  List<Map<String, String>> _parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final d = jsonDecode(raw);
      if (d is! List) return [];
      return d.whereType<Map>().map((e) {
        final m = Map<String, dynamic>.from(e);
        return {
          'banco': (m['banco'] ?? '').toString(),
          'telefono': (m['telefono'] ?? '').toString(),
          'cedula': (m['cedula'] ?? m['rif'] ?? '').toString(),
          'titular': (m['titular'] ?? m['nombre'] ?? '').toString(),
        };
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _guardar() async {
    final repo = ref.read(posRepoProvider);
    if (repo == null) return;
    setState(() => _guardando = true);
    try {
      final limpio = _cuentas.where((c) => c.values.any((v) => v.trim().isNotEmpty)).toList();
      await repo.setSetting(_key, jsonEncode(limpio));
      if (!mounted) return;
      setState(() { _cuentas = limpio; _guardando = false; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cuentas de Pago Móvil guardadas.')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  Future<void> _editar({int? index}) async {
    final actual = index != null ? _cuentas[index] : <String, String>{};
    final banco = TextEditingController(text: actual['banco'] ?? '');
    final telefono = TextEditingController(text: actual['telefono'] ?? '');
    final cedula = TextEditingController(text: actual['cedula'] ?? '');
    final titular = TextEditingController(text: actual['titular'] ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(index == null ? 'Agregar cuenta Pago Móvil' : 'Editar cuenta'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: banco, decoration: const InputDecoration(labelText: 'Banco')),
              const SizedBox(height: 8),
              TextField(controller: telefono, decoration: const InputDecoration(labelText: 'Teléfono'), keyboardType: TextInputType.phone),
              const SizedBox(height: 8),
              TextField(controller: cedula, decoration: const InputDecoration(labelText: 'Cédula / RIF')),
              const SizedBox(height: 8),
              TextField(controller: titular, decoration: const InputDecoration(labelText: 'Titular')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true) return;
    final nuevo = {
      'banco': banco.text.trim(),
      'telefono': telefono.text.trim(),
      'cedula': cedula.text.trim(),
      'titular': titular.text.trim(),
    };
    setState(() {
      if (index == null) {
        _cuentas = [..._cuentas, nuevo];
      } else {
        _cuentas = [..._cuentas]..[index] = nuevo;
      }
    });
  }

  void _eliminar(int index) {
    setState(() { _cuentas = [..._cuentas]..removeAt(index); });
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
                'Cuentas Pago Móvil (menú web)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: scheme.onSurface),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _editar(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Agregar'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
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
          'Estas cuentas se muestran al cliente en el menú web cuando elige Pago Móvil. Puedes configurar varias.',
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        if (_cuentas.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('No hay cuentas configuradas.', style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
          ),
        ..._cuentas.asMap().entries.map((e) {
          final i = e.key;
          final c = e.value;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(Icons.account_balance_outlined, color: scheme.primary),
              title: Text(c['banco']?.isNotEmpty == true ? c['banco']! : 'Cuenta ${i + 1}'),
              subtitle: Text([
                if ((c['telefono'] ?? '').isNotEmpty) 'Tel: ${c['telefono']}',
                if ((c['cedula'] ?? '').isNotEmpty) 'CI/RIF: ${c['cedula']}',
                if ((c['titular'] ?? '').isNotEmpty) 'Titular: ${c['titular']}',
              ].join(' · ')),
              trailing: Wrap(
                spacing: 4,
                children: [
                  IconButton(tooltip: 'Editar', onPressed: () => _editar(index: i), icon: Icon(Icons.edit_outlined, color: scheme.primary)),
                  IconButton(tooltip: 'Eliminar', onPressed: () => _eliminar(i), icon: Icon(Icons.delete_outline, color: scheme.error)),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
