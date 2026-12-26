import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/hostel_conexion.dart';
import '../../data/hostel_conexion_estado.dart';
import '../../data/hostel_libro_huespedes.dart';
import '../../data/hostel_reporte_providers.dart';
import '../../data/hostel_whatsapp_avisos.dart';

/// Pantalla para visualizar y enviar el Libro Oficial de Registro de Huéspedes (INMV).
///
/// Muestra el documento con el formato oficial del Instituto Nacional de Migración
/// (Venezuela) — bordes de caja y columnas alineadas — dentro de un área con
/// scroll para que sea legible en cualquier tamaño de pantalla.
/// El mismo texto se usa para enviarlo al grupo de WhatsApp de Hostelería.
class HuespedesLibroScreen extends ConsumerStatefulWidget {
  const HuespedesLibroScreen({super.key, this.fecha});

  /// Fecha específica a mostrar. Si es null, muestra el día actual.
  final DateTime? fecha;

  @override
  ConsumerState<HuespedesLibroScreen> createState() =>
      _HuespedesLibroScreenState();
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
    ref.refresh(hostelLibroHuespedesProvider(_fechaSeleccionada));
    setState(() => _estaCargando = false);
  }

  Future<void> _enviarAlWhatsApp(
      List<HostelReservaConDetalles> huespedes) async {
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
    final huespedesAsync =
        ref.watch(hostelLibroHuespedesProvider(_fechaSeleccionada));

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
        loading: () => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(
                'Cargando libro de huéspedes…',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_off,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 8),
                SelectableText(
                  mensajeFalloConexionHosteleria(e).isEmpty
                      ? 'Error: $e'
                      : mensajeFalloConexionHosteleria(e),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    await ref
                        .read(hostelConexionProvider.notifier)
                        .reintentar();
                    ref.invalidate(
                      hostelLibroHuespedesProvider(_fechaSeleccionada),
                    );
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
              ],
            ),
          ),
        ),
        data: (huespedes) {
          final estaVacio = huespedes.isEmpty;
          final texto =
              hostelLibroHuespedesTexto(huespedes, _fechaSeleccionada);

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
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: SelectableText(
                            texto,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
