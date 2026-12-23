import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/hostel_libro_huespedes.dart';
import '../../data/hostel_reporte_providers.dart';
import '../../data/hostel_whatsapp_avisos.dart';

/// Pantalla para visualizar y enviar el Libro Oficial de Registro de Huéspedes (INMV).
///
/// La visualización en pantalla muestra filas de tabla normales. El documento
/// literal con formato INMV solo se genera para enviarlo por WhatsApp.
class HuespedesLibroScreen extends ConsumerStatefulWidget {
  const HuespedesLibroScreen({super.key, this.fecha});

  /// Fecha específica a mostrar. Si es null, muestra el día actual.
  final DateTime? fecha;

  @override
  ConsumerState<HuespedesLibroScreen> createState() => _HuespedesLibroScreenState();
}

class _HuespedesLibroScreenState extends ConsumerState<HuespedesLibroScreen> {
  late DateTime _fechaSeleccionada;
  bool _estaCargando = false;

  @override
  void initState() {
    super.initState();
    _fechaSeleccionada = widget.fecha ?? DateTime.now();
  }

  Future<void> _actualizarLibro() async {
    setState(() => _estaCargando = true);
    await ref.refresh(hostelLibroHuespedesProvider(_fechaSeleccionada));
    setState(() => _estaCargando = false);
  }

  Future<void> _enviarAlWhatsApp(List<HostelReservaConDetalles> huespedes) async {
    final avisos = ref.read(hostelWhatsappAvisosProvider);
    if (avisos == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('WhatsApp no está configurado')),
      );
      return;
    }

    final texto = hostelLibroHuespedesTexto(huespedes, _fechaSeleccionada);
    final ok = await avisos.enviarReporteDiario(texto);

    if (!context.mounted) return;

    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Libro enviado al grupo de WhatsApp')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Se encoló el envío del libro')),
      );
    }
  }

  void _seleccionarFecha(BuildContext context) async {
    final hoy = DateTime.now();
    final primeraFecha = DateTime(hoy.year, hoy.month, 1);
    final ultimaFecha = DateTime(hoy.year, hoy.month, hoy.day, 23, 59, 59);

    final fechaSeleccionada = await showDatePicker(
      context: context,
      initialDate: _fechaSeleccionada,
      firstDate: primeraFecha,
      lastDate: ultimaFecha,
    );

    if (fechaSeleccionada != null) {
      setState(() => _fechaSeleccionada = fechaSeleccionada);
    }
  }

  @override
  Widget build(BuildContext context) {
    final huespedesAsync = ref.watch(hostelLibroHuespedesProvider(_fechaSeleccionada));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Libro de Huéspedes (INMV)'),
        actions: [
          IconButton(
            tooltip: 'Cambiar fecha',
            icon: const Icon(Icons.calendar_today),
            onPressed: () => _seleccionarFecha(context),
          ),
          IconButton(
            tooltip: 'Refrescar',
            icon: const Icon(Icons.refresh),
            onPressed: _actualizarLibro,
          ),
        ],
      ),
      body: huespedesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: SelectableText(
            'Error: $e',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        data: (huespedes) {
          final estaVacio = huespedes.isEmpty;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Text(
                      'Fecha: ${_fechaSeleccionada.day.toString().padLeft(2, '0')}/${_fechaSeleccionada.month.toString().padLeft(2, '0')}/${_fechaSeleccionada.year}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    if (!estaVacio)
                      FilledButton.icon(
                        icon: const Icon(Icons.message),
                        label: const Text('Enviar al WhatsApp'),
                        onPressed: () => _enviarAlWhatsApp(huespedes),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: estaVacio
                    ? const Center(child: Text('Sin registros hoy'))
                    : _LibroHuespedesTabla(huespedes: huespedes),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Tabla de filas del libro de huéspedes para visualización en pantalla.
///
/// El documento literal con bordes de caja (formato INMV) se reserva para el
/// envío por WhatsApp; aquí se muestran filas normales legibles.
class _LibroHuespedesTabla extends StatelessWidget {
  const _LibroHuespedesTabla({required this.huespedes});

  final List<HostelReservaConDetalles> huespedes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SingleChildScrollView(
        child: Table(
          border: TableBorder.all(color: scheme.outlineVariant),
          columnWidths: {
            0: const FixedColumnWidth(42),
            1: const FixedColumnWidth(150),
            2: const FixedColumnWidth(112),
            3: const FixedColumnWidth(64),
            4: const FixedColumnWidth(128),
            5: const FixedColumnWidth(128),
            6: const FixedColumnWidth(56),
            7: const FixedColumnWidth(140),
          },
          children: [
            TableRow(
              decoration: BoxDecoration(color: scheme.surfaceContainerHighest),
              children: [
                _encabezado('Nro', context),
                _encabezado('Huésped', context),
                _encabezado('Documento', context),
                _encabezado('Hab.', context),
                _encabezado('Ingreso', context),
                _encabezado('Salida', context),
                _encabezado('Pers.', context),
                _encabezado('Grupo', context),
              ],
            ),
            ..._filasHuespedes(context),
          ],
        ),
      ),
    );
  }

  List<TableRow> _filasHuespedes(BuildContext context) {
    final filas = <TableRow>[];
    for (var i = 0; i < huespedes.length; i++) {
      final r = huespedes[i];
      filas.add(
        TableRow(
          children: [
            _celda('${i + 1}', context),
            _celda(r.huespedNombreCompleto, context),
            _celda(
              '${r.huespedTipoDocumento ?? ''} ${r.huespedNumeroDocumento ?? ''}'.trim(),
              context,
            ),
            _celda(r.habitacionNumero ?? '', context),
            _celda(
              '${r.fechaIngresoFormatted} ${r.horaEntradaFormatted}',
              context,
            ),
            _celda(
              '${r.fechaSalidaFormatted} ${r.horaSalidaFormatted}',
              context,
            ),
            _celda(r.personas.toString(), context),
            _celda(r.grupoNombre ?? '', context),
          ],
        ),
      );
      for (final a in r.acompanantes) {
        filas.add(
          TableRow(
            children: [
              _celda('', context),
              _celda('Acomp.: ${a.nombreCompleto}', context),
              _celda(
                '${a.tipoDocumento ?? ''} ${a.numeroDocumento ?? ''}'.trim(),
                context,
              ),
              _celda(r.habitacionNumero ?? '', context),
              _celda('', context),
              _celda('', context),
              _celda('', context),
              _celda('', context),
            ],
          ),
        );
      }
    }
    return filas;
  }

  Widget _encabezado(String texto, BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Text(
        texto,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 11,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _celda(String texto, BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Text(
        texto,
        style: const TextStyle(fontSize: 11),
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      ),
    );
  }
}
