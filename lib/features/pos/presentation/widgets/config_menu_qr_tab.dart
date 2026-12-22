import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../data/pos_providers.dart';

class ConfigMenuQrTab extends ConsumerStatefulWidget {
  const ConfigMenuQrTab({super.key});

  @override
  ConsumerState<ConfigMenuQrTab> createState() => _ConfigMenuQrTabState();
}

class _ConfigMenuQrTabState extends ConsumerState<ConfigMenuQrTab> {
  static const _keyBase = 'menu_qr_base_url';
  static const _keySecret = 'menu_qr_mesa_secret';
  final _baseCtrl = TextEditingController();
  final _secretCtrl = TextEditingController();
  bool _cargando = true;
  bool _guardando = false;
  String _filtro = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _baseCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final repo = ref.read(posRepoProvider);
    if (repo == null) {
      if (mounted) setState(() => _cargando = false);
      return;
    }
    try {
      final base = await repo.getSetting(_keyBase);
      final secret = await repo.getSetting(_keySecret);
      if (mounted) {
        _baseCtrl.text = base ?? '';
        _secretCtrl.text = secret ?? '';
        setState(() => _cargando = false);
      }
    } catch (_) {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _guardar() async {
    final repo = ref.read(posRepoProvider);
    if (repo == null) return;
    setState(() => _guardando = true);
    try {
      await repo.setSetting(_keyBase, _normalizarBase(_baseCtrl.text));
      final s = _secretCtrl.text.trim();
      if (s.isNotEmpty) {
        await repo.setSetting(_keySecret, s);
      }
      if (!mounted) return;
      setState(() => _guardando = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Configuración de QR guardada.')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  String _normalizarBase(String v) {
    var s = v.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  String _secret() => _secretCtrl.text.trim();

  String _hmacMesa(int mesaId) {
    final secret = _secret();
    final key = utf8.encode(secret);
    final msg = utf8.encode('mesa:$mesaId');
    final digest = Hmac(sha256, key).convert(msg).toString();
    return digest.substring(0, 24);
  }

  String? _urlHabitaciones() {
    final base = _normalizarBase(_baseCtrl.text);
    if (base.isEmpty) return null;
    return '$base/?tipo=habitacion';
  }

  String? _urlPickup() {
    final base = _normalizarBase(_baseCtrl.text);
    if (base.isEmpty) return null;
    return '$base/?tipo=pickup';
  }

  String? _urlMesa(int mesaId) {
    final base = _normalizarBase(_baseCtrl.text);
    if (base.isEmpty) return null;
    final secret = _secret();
    if (secret.isEmpty) return null;
    final t = _hmacMesa(mesaId);
    return '$base/?tipo=mesa&id=$mesaId&t=$t';
  }

  Future<void> _descargarQr({
    required String titulo,
    required String subtitulo,
    required String data,
    required String nombreArchivo,
  }) async {
    try {
      final bytes = await _buildPdf(titulo: titulo, subtitulo: subtitulo, data: data);
      final loc = await getSaveLocation(
        suggestedName: nombreArchivo,
        acceptedTypeGroups: const [XTypeGroup(label: 'PDF', extensions: ['pdf'])],
      );
      if (loc == null) return;
      final file = XFile.fromData(bytes, mimeType: 'application/pdf', name: nombreArchivo);
      await file.saveTo(loc.path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('QR guardado: $nombreArchivo')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo generar el QR: $e')));
    }
  }

  Future<Uint8List> _buildPdf({
    required String titulo,
    required String subtitulo,
    required String data,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: [
              pw.Text(titulo, style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 6),
              pw.Text(subtitulo, style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
              pw.SizedBox(height: 18),
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: data,
                width: 260,
                height: 260,
                drawText: false,
              ),
              pw.SizedBox(height: 14),
              pw.Text('Escanea para ver el menú y hacer tu pedido',
                  style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700)),
              pw.SizedBox(height: 6),
              pw.Text(data, style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey500), textAlign: pw.TextAlign.center),
            ],
          );
        },
      ),
    );
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_cargando) return const Center(child: CircularProgressIndicator());
    final mesasAsync = ref.watch(mesasProvider);
    final base = _normalizarBase(_baseCtrl.text);
    final secret = _secret();
    final urlHab = _urlHabitaciones();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('QR del menú web', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: scheme.onSurface)),
        const SizedBox(height: 6),
        Text(
          'Configura la URL estable (GitHub Pages) y el secreto de mesas para generar/descargar QRs. '
          'El QR de mesa identifica la mesa; el de habitaciones permite elegir la habitación.',
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _baseCtrl,
          decoration: const InputDecoration(
            labelText: 'URL base del menú (GitHub Pages)',
            hintText: 'https://usuario.github.io/Lycoris-System/menu',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _secretCtrl,
          decoration: const InputDecoration(
            labelText: 'Secreto QR de mesas (HMAC)',
            hintText: 'Debe coincidir con MENU_MESA_SECRET del bot (o WHATSAPP_BOT_TOKEN)',
            border: OutlineInputBorder(),
          ),
          obscureText: true,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            FilledButton.icon(
              onPressed: _guardando ? null : _guardar,
              icon: _guardando
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined, size: 18),
              label: const Text('Guardar'),
            ),
            const SizedBox(width: 12),
            if (base.isEmpty)
              Text('Falta la URL base.', style: TextStyle(color: scheme.error, fontSize: 12)),
          ],
        ),
        const SizedBox(height: 18),
        Card(
          child: ListTile(
            leading: Icon(Icons.hotel_outlined, color: scheme.primary),
            title: const Text('QR habitaciones (selector)'),
            subtitle: Text(urlHab ?? 'Configura la URL base para generar este QR.',
                style: TextStyle(fontSize: 12, color: urlHab == null ? scheme.error : scheme.onSurfaceVariant)),
            trailing: FilledButton.tonalIcon(
              onPressed: urlHab == null
                  ? null
                  : () => _descargarQr(
                        titulo: 'Menú',
                        subtitulo: 'Habitaciones · escanea y elige tu habitación',
                        data: urlHab,
                        nombreArchivo: 'qr-menu-habitaciones.pdf',
                      ),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Descargar'),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: Icon(Icons.person_outline, color: scheme.primary),
            title: const Text('QR particular / para llevar (URL para compartir)'),
            subtitle: SelectableText(
              _urlPickup() ?? 'Configura la URL base para generar este QR.',
              style: TextStyle(fontSize: 12, color: _urlPickup() == null ? scheme.error : scheme.onSurfaceVariant),
            ),
            trailing: FilledButton.tonalIcon(
              onPressed: _urlPickup() == null
                  ? null
                  : () => _descargarQr(
                        titulo: 'Menú',
                        subtitulo: 'Pide desde aquí · particular / para llevar',
                        data: _urlPickup()!,
                        nombreArchivo: 'qr-menu-particular.pdf',
                      ),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Descargar QR'),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text('QR por mesa', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: scheme.onSurface)),
            ),
            SizedBox(
              width: 220,
              child: TextField(
                decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Filtrar mesa'),
                onChanged: (v) => setState(() => _filtro = v.trim().toLowerCase()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (secret.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Ingresa el secreto para generar QRs de mesa (debe coincidir con el bot).',
                style: TextStyle(color: scheme.error, fontSize: 12)),
          ),
        mesasAsync.when(
          loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Text('Error cargando mesas: $e', style: TextStyle(color: scheme.error)),
          data: (mesas) {
            final lista = mesas.where((m) {
              if (_filtro.isEmpty) return true;
              final t = '${m.numero} ${m.nombre ?? ''} ${m.zona ?? ''}'.toLowerCase();
              return t.contains(_filtro);
            }).toList();
            if (lista.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(12),
                child: Text('No hay mesas para mostrar.', style: TextStyle(color: scheme.onSurfaceVariant)),
              );
            }
            return Column(
              children: lista.map((m) {
                final url = _urlMesa(m.id);
                final label = [m.numero, if (m.nombre != null && m.nombre!.isNotEmpty) m.nombre].join(' · ');
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Icon(Icons.table_bar_outlined, color: scheme.primary),
                    title: Text('Mesa $label'),
                    subtitle: Text(url ?? 'Configura URL base y secreto.',
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: url == null ? scheme.error : scheme.onSurfaceVariant)),
                    trailing: IconButton.filledTonal(
                      tooltip: 'Descargar QR',
                      onPressed: url == null
                          ? null
                          : () => _descargarQr(
                                titulo: 'Mesa ${m.numero}',
                                subtitulo: 'Escanea para ver el menú y pedir',
                                data: url,
                                nombreArchivo: 'qr-menu-mesa-${m.numero}.pdf',
                              ),
                      icon: const Icon(Icons.download_outlined),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}
