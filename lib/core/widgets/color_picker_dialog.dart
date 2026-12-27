import 'package:flutter/material.dart';

Future<String?> showColorPickerDialog({
  required BuildContext context,
  required String colorInicial,
  String titulo = 'Seleccionar color',
}) async {
  return showDialog<String>(
    context: context,
    builder: (_) => _ColorPickerDialog(colorInicial: colorInicial, titulo: titulo),
  );
}

Color hexToColor(String hex) {
  final v = hex.replaceFirst('#', '');
  if (v.length == 6) {
    return Color(int.parse('FF$v', radix: 16));
  }
  return Colors.grey;
}

String colorToHex(Color color) {
  return '#${color.value.toRadixString(16).padLeft(8, '0').substring(2, 8).toUpperCase()}';
}

const List<String> _coloresPaleta = [
  '#FF6F00', '#E53935', '#43A047', '#1E88E5', '#8E24AA',
  '#00ACC1', '#FFEB3B', '#795548', '#9C27B0', '#F44336',
  '#00BFA5', '#FF9800', '#607D8B', '#E91E63', '#00E676',
  '#D81B60', '#303F9F', '#FF5252', '#4CAF50', '#2196F3',
];

class _ColorPickerDialog extends StatefulWidget {
  final String colorInicial;
  final String titulo;

  const _ColorPickerDialog({
    required this.colorInicial,
    required this.titulo,
  });

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late String _colorHex;

  @override
  void initState() {
    super.initState();
    _colorHex = widget.colorInicial;
  }

  Color _colorSeleccionado() => hexToColor(_colorHex);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colorSel = _colorSeleccionado();
    final esOscuro = colorSel.computeLuminance() < 0.5;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: _buildContenido(context, scheme, colorSel, esOscuro),
        ),
      ),
    );
  }

  Widget _buildContenido(BuildContext context, ColorScheme scheme, Color colorSel, bool esOscuro) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.titulo,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),

        const Text('Matiz', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Slider(
                value: _hueDesdeHex(_colorHex),
                onChanged: (val) {
                  final c = _hsvToColor(val, _saturacionDesdeHex(_colorHex), _valorDesdeHex(_colorHex));
                  setState(() => _colorHex = colorToHex(c));
                },
                min: 0,
                max: 360,
                activeColor: colorSel,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        const Text('Saturación', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Slider(
                value: _saturacionDesdeHex(_colorHex),
                onChanged: (val) {
                  final c = _hsvToColor(_hueDesdeHex(_colorHex), val, _valorDesdeHex(_colorHex));
                  setState(() => _colorHex = colorToHex(c));
                },
                min: 0,
                max: 1,
                activeColor: colorSel,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        const Text('Brillo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Slider(
                value: _valorDesdeHex(_colorHex),
                onChanged: (val) {
                  final c = _hsvToColor(_hueDesdeHex(_colorHex), _saturacionDesdeHex(_colorHex), val);
                  setState(() => _colorHex = colorToHex(c));
                },
                min: 0,
                max: 1,
                activeColor: colorSel,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),

        Row(
          children: [
            Expanded(
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Código hexadecimal',
                  hintText: '#FF5733',
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                controller: TextEditingController(text: _colorHex),
                onChanged: (v) {
                  final h = v.trim().toUpperCase();
                  if (RegExp(r'^#?[0-9A-Fa-f]{6}$').hasMatch(h)) {
                    setState(() => _colorHex = h.startsWith('#') ? h : '#$h');
                  }
                },
                maxLength: 7,
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 56,
              height: 48,
              decoration: BoxDecoration(
                color: colorSel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Center(
                child: Text(
                  _colorHex,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: esOscuro ? Colors.white : Colors.black,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        const Text('Paleta rápida', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hex in _coloresPaleta)
              GestureDetector(
                onTap: () => setState(() => _colorHex = hex),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: hexToColor(hex),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _colorHex == hex
                          ? (esOscuro ? Colors.white : Colors.black)
                          : scheme.outlineVariant,
                      width: 2,
                    ),
                  ),
                  child: _colorHex == hex
                      ? const Icon(Icons.check, size: 16, color: Colors.white)
                      : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: 24),

        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context, _colorHex),
              child: const Text('Seleccionar'),
            ),
          ],
        ),
      ],
    );
  }
}

double _hueDesdeHex(String hex) {
  final c = hexToColor(hex);
  return _rgbToHSV(c.red, c.green, c.blue).$1;
}

double _saturacionDesdeHex(String hex) {
  final c = hexToColor(hex);
  return _rgbToHSV(c.red, c.green, c.blue).$2;
}

double _valorDesdeHex(String hex) {
  final c = hexToColor(hex);
  return _rgbToHSV(c.red, c.green, c.blue).$3;
}

(double, double, double) _rgbToHSV(int r, int g, int b) {
  final rf = r / 255.0;
  final gf = g / 255.0;
  final bf = b / 255.0;
  final max = rf > gf ? (rf > bf ? rf : bf) : (gf > bf ? gf : bf);
  final min = rf < gf ? (rf < bf ? rf : bf) : (gf < bf ? gf : bf);
  final delta = max - min;
  double h = 0;
  if (delta != 0) {
    if (max == rf) h = ((gf - bf) / delta) % 6;
    else if (max == gf) h = ((bf - rf) / delta) + 2;
    else h = ((rf - gf) / delta) + 4;
    h *= 60;
    if (h < 0) h += 360;
  }
  final s = max == 0 ? 0 : delta / max;
  return (h as double, s as double, max as double);
}

Color _hsvToColor(double h, double s, double v) {
  final c = v * 255;
  final x = v * 255 * (1 - (h / 60 % 2 - 1).abs());
  final m = v * 255 * (1 - s);
  int r, g, b;
  if (h >= 0 && h < 60) {
    r = c.toInt();
    g = x.toInt();
    b = m.toInt();
  } else if (h >= 60 && h < 120) {
    r = x.toInt();
    g = c.toInt();
    b = m.toInt();
  } else if (h >= 120 && h < 180) {
    r = m.toInt();
    g = c.toInt();
    b = x.toInt();
  } else if (h >= 180 && h < 240) {
    r = m.toInt();
    g = x.toInt();
    b = c.toInt();
  } else if (h >= 240 && h < 300) {
    r = x.toInt();
    g = m.toInt();
    b = c.toInt();
  } else {
    r = c.toInt();
    g = m.toInt();
    b = x.toInt();
  }
  return Color.fromARGB(
    255,
    r.clamp(0, 255),
    g.clamp(0, 255),
    b.clamp(0, 255),
  );
}
