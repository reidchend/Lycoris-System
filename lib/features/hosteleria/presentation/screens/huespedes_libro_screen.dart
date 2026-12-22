import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/hostel_libro_huespedes.dart';
import '../../data/hostel_reporte_providers.dart';
import '../../data/hostel_whatsapp_avisos.dart';

/// Pantalla para visualizar y enviar el Libro Oficial de Registro de Huéspedes (INMV).
///
/// Muestra el libro conforme al formato del Instituto Nacional de Migración (Venezuela)
/// y permite enviarlo al grupo de WhatsApp de Hostelería.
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

  Future<void> _enviarAlWhatsApp(List<HostelReservaConDetalles> huéspedes) async {
    final avisos = ref.read(hostelWhatsappAvisosProvider);
    if (avisos == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('WhatsApp no está configurado')),
      );
      return;
    }

    final texto = hostelLibroHuespedesTexto(huéspedes, _fechaSeleccionada);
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
    final huéspedesAsync = ref.watch(hostelLibroHuespedesProvider(_fechaSeleccionada));
    final scheme = Theme.of(context).colorScheme;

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
      body: huéspedesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: SelectableText(
            'Error: $e',
            style: TextStyle(color: scheme.error),
          ),
        ),
        data: (huéspedes) {
          final texto = hostelLibroHuespedesTexto(huéspedes, _fechaSeleccionada);
          final estaVacio = huéspedes.isEmpty;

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
                        icon: const Icon(Icons.whatsapp),
                        label: const Text('Enviar al WhatsApp'),
                        onPressed: () => _enviarAlWhatsApp(huéspedes),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final ancho = constraints.maxWidth;
                    final fontSize = ancho > 800 ? 12.0 : 14.0;

                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: SelectableText(
                        texto,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: fontSize,
                          height: 1.3,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}