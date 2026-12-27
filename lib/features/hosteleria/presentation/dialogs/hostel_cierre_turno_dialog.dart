import 'package:flutter/material.dart';

import '../../../../core/models/pos_cierre_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../pos/data/reporte_cierre_texto.dart';

/// Resultado del diálogo de cierre.
class HostelCierreResult {
  const HostelCierreResult({required this.confirmed, this.enviarLibro = false});

  final bool confirmed;
  final bool enviarLibro;
}

/// Diálogo de cierre del turno de Hostelería.
///
/// Devuelve un resultado con la confirmación y si se debe enviar el libro de huéspedes.
Future<HostelCierreResult> showHostelCierreTurnoDialog(
  BuildContext context,
  CierreCaja cierre, {
  bool mostrarOpcionLibro = false,
}) async {
  final result = await showDialog<HostelCierreResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _HostelCierreTurnoDialog(cierre: cierre, mostrarOpcionLibro: mostrarOpcionLibro),
  );
  return result ?? const HostelCierreResult(confirmed: false);
}

class _HostelCierreTurnoDialog extends StatefulWidget {
  const _HostelCierreTurnoDialog({required this.cierre, this.mostrarOpcionLibro = false});

  final CierreCaja cierre;
  final bool mostrarOpcionLibro;

  @override
  State<_HostelCierreTurnoDialog> createState() => _HostelCierreTurnoDialogState();
}

class _HostelCierreTurnoDialogState extends State<_HostelCierreTurnoDialog> {
  bool _enviarLibro = false;

  String _duracion() {
    final a = DateTime.tryParse(widget.cierre.abiertaEn)?.toLocal();
    final b = DateTime.tryParse(widget.cierre.cerradaEn)?.toLocal();
    if (a == null || b == null) return 'Desconocida';
    final d = b.difference(a);
    return '${d.inHours}h ${d.inMinutes % 60}m';
  }

  bool get _turnoCorto {
    final a = DateTime.tryParse(widget.cierre.abiertaEn)?.toLocal();
    if (a == null) return false;
    return DateTime.now().difference(a).inHours < 8;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = widget.cierre;
    final hoy = DateTime.now();
    final esUltimoTurnoDelDia = !_turnoCorto; // Simplificación: si no es turno corto, es último del día

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.lock_clock, color: scheme.primary),
          const SizedBox(width: 8),
          const Expanded(child: Text('Cierre de turno · Hostelería')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (esUltimoTurnoDelDia) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  border: Border.all(color: scheme.outlineVariant),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.schedule, color: appColor(context, 'info')),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Último turno del día (${hoy.day}/${hoy.month}/${hoy.year})',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text('Resumen del corte',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _Fila('Caja inicial', '\$${fmtNumCierre(c.cajaInicial)}'),
            _Fila('Total cobrado', '\$${fmtNumCierre(c.totalVentas)}'),
            const Divider(height: 16),
            _Fila(
              'Caja final',
              '\$${fmtNumCierre(c.cajaFinal)}',
              bold: true,
              color: scheme.primary,
            ),
            if (c.reporteSimple.porUsuario.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Participantes',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final u in c.reporteSimple.porUsuario)
                _Fila(
                  '${u.nombre}${u.esAperturista ? ' (aperturó)' : ''}',
                  '${u.ventas} cobros · \$${fmtNumCierre(u.total)}',
                ),
            ],
            const SizedBox(height: 16),
            if (widget.mostrarOpcionLibro)
              CheckboxListTile(
                title: const Text('Enviar libro de huéspedes (INMV)'),
                subtitle: const Text('Libro Oficial de Registro de Entrada y Salida'),
                value: _enviarLibro,
                onChanged: (v) => setState(() => _enviarLibro = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            const SizedBox(height: 16),
            Text('Detalles de la sesión',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _Fila('Aperturó', c.usuarioNombre),
            if (c.cerradoPorNombre.isNotEmpty)
              _Fila('Cerró', c.cerradoPorNombre),
            _Fila('Apertura', fmtFechaCierre(c.abiertaEn)),
            _Fila('Cierre', fmtFechaCierre(c.cerradaEn)),
            _Fila('Duración', _duracion()),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline,
                      size: 18, color: scheme.onPrimaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Al confirmar se cierra el turno, se guarda el corte y '
                      'se envía el reporte al grupo de Hostelería por WhatsApp.',
                      style:
                          TextStyle(fontSize: 12, color: scheme.onPrimaryContainer),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.book_outlined),
                    label: const Text('Libro Huéspedes'),
                    onPressed: () {
                      // Placeholder para envío del libro
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check_circle),
                    label: const Text('Confirmar cierre'),
                    onPressed: () => Navigator.pop(context, HostelCierreResult(confirmed: true, enviarLibro: _enviarLibro)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(context, const HostelCierreResult(confirmed: false)),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila(this.label, this.valor, {this.bold = false, this.color});

  final String label;
  final String valor;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          Text(
            valor,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                  color: color,
                ),
          ),
        ],
      ),
    );
  }
}