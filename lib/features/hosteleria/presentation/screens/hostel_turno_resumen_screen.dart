import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/hostel_reporte_providers.dart';
import '../../data/hostel_session.dart';
import '../../data/metodo_pago_models.dart';
import '../../data/hosteleria_providers.dart' show hostelTurnosRepoProvider;
import 'huespedes_diarios_report_screen.dart';
import 'huespedes_libro_screen.dart';

/// Resumen del turno actual para el recepcionista:
/// - acceso al libro de ingreso (huéspedes diarios)
/// - habitaciones vendidas/ocupadas durante el turno
class HostelTurnoResumenScreen extends ConsumerWidget {
  const HostelTurnoResumenScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sesion = ref.watch(hostelSessionProvider);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mi turno'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: () {
              ref.invalidate(hostelReservasTurnoProvider);
              ref.invalidate(hostelSesionPorIdProvider);
              ref.invalidate(hostelHuespedesDiariosProvider);
              ref.invalidate(hostelPagosTurnoProvider);
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _LibroIngresoCard(scheme: scheme),
          const SizedBox(height: 16),
          if (sesion == null || !sesion.tieneTurno)
            _SinTurnoCard(scheme: scheme)
          else
            _HistorialTurnoCard(
              sesionId: sesion.sesionId,
              operador: sesion.usuario.nombre,
            ),
        ],
      ),
    );
  }
}

class _LibroIngresoCard extends ConsumerWidget {
  const _LibroIngresoCard({required this.scheme});
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book_outlined, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Libro de ingreso de clientes',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Reporte diario de huéspedes (check-in, check-out y en casa). '
              'Podés filtrar por rango e imprimir o exportar a Excel.',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () {
                    final ahora = DateTime.now();
                    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
                    ref.read(hostelReporteRangoProvider.notifier).state =
                        ReporteRango(desde: hoy, hasta: hoy);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const HuespedesDiariosReportScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.today_outlined, size: 18),
                  label: const Text('Ver hoy'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const HuespedesDiariosReportScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.date_range_outlined, size: 18),
                  label: const Text('Elegir rango'),
                ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const HuespedesLibroScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.book, size: 18),
                  label: const Text('Libro INMV'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SinTurnoCard extends StatelessWidget {
  const _SinTurnoCard({required this.scheme});
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No hay un turno activo asociado. El historial por turno se '
                'muestra cuando iniciás sesión en un turno.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta con el historial del turno: habitaciones vendidas/ocupadas.
///
/// Usa [StatefulWidget] con [Consumer] interno para mantener el estado del
/// rango de fechas (`_desde`, `_hasta`) sin que cambie en cada build, lo que
/// causaba titileo infinito del `family` provider.
class _HistorialTurnoCard extends StatefulWidget {
  const _HistorialTurnoCard({
    required this.sesionId,
    required this.operador,
  });

  final int sesionId;
  final String operador;

  @override
  State<_HistorialTurnoCard> createState() => _HistorialTurnoCardState();
}

class _HistorialTurnoCardState extends State<_HistorialTurnoCard> {
  DateTime? _desde;
  DateTime? _hasta;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        final turnosRepo = ref.watch(hostelTurnosRepoProvider);
        final reporteRepo = ref.watch(hostelReporteRepoProvider);

        if (turnosRepo == null || reporteRepo == null) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline,
                      size: 48, color: Theme.of(context).colorScheme.error),
                  const SizedBox(height: 12),
                  Text(
                    'Base de datos no disponible',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Las tablas de turnos de Hostelería aún no están inicializadas. '
                    'Iniciá sesión para crear el turno.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // Usar el provider de sesión en lugar de FutureBuilder para evitar que
        // el futuro se reconstruya en cada build y cause titileo.
        final sesionAsync =
            ref.watch(hostelSesionPorIdProvider(widget.sesionId));

        return sesionAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: SelectableText(
              'Error cargando turno: $e',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          data: (sesion) {
            // Calcular el rango una sola vez y guardarlo en el estado para que
            // el family provider no se reinicie en cada build.
            if (_desde == null || _hasta == null) {
              _desde = _parseDate(sesion?.abiertaEn) ??
                  DateTime.now().subtract(const Duration(hours: 12));
              _hasta = _parseDate(sesion?.cerradaEn) ?? DateTime.now();
            }

            final rangoArgs = (
              sesionId: widget.sesionId,
              desde: _desde!,
              hasta: _hasta!,
            );
            final async = ref.watch(hostelReservasTurnoProvider(rangoArgs));
            final pagosAsync = ref.watch(hostelPagosTurnoProvider(rangoArgs));
            final scheme = Theme.of(context).colorScheme;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.hotel, color: scheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Habitaciones vendidas / ocupadas en mi turno',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Turno #${widget.sesionId} · ${widget.operador} · '
                      'desde ${_fmtDateTime(_desde!)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    async.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (e, _) => SelectableText(
                        'Error cargando historial: $e',
                        style: TextStyle(color: scheme.error),
                      ),
                      data: (items) {
                        // Pagos del turno agrupados por reserva: alimentan la
                        // columna de método y el detalle de cada venta.
                        final pagosPorReserva = <int, List<PagoTurnoResumen>>{};
                        for (final p in pagosAsync.valueOrNull ?? const []) {
                          if (p.reservaId == null) continue;
                          pagosPorReserva
                              .putIfAbsent(p.reservaId!, () => [])
                              .add(p);
                        }
                        List<String> metodosDe(int reservaId) {
                          final nombres = <String>[];
                          for (final p
                              in pagosPorReserva[reservaId] ?? const []) {
                            final nombre = MetodoPago.nombreDe(p.metodo);
                            if (!nombres.contains(nombre)) nombres.add(nombre);
                          }
                          return nombres;
                        }

                        final pendientes = items
                            .where((r) => r.saldoPendiente > 0.005)
                            .toList();
                        if (items.isEmpty) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'Todavía no hay habitaciones ocupadas o cobradas '
                              'en este turno.',
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          );
                        }
                        final total = items.fold<double>(
                            0, (s, i) => s + i.totalCobradoTurno);
                        final totalPend = items.fold<double>(
                            0, (s, i) => s + i.saldoPendiente);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${items.length} habitación(es) · Cobrado en turno: '
                              '\$${total.toStringAsFixed(0)}'
                              '${totalPend > 0.005 ? ' · Cuenta pendiente: \$${totalPend.toStringAsFixed(0)}' : ''}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                            if (pendientes.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                '${pendientes.length} con ingreso dado y cuenta '
                                'pendiente (incluidas en la tabla).',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.tertiary,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                columnSpacing: 16,
                                headingRowColor:
                                    WidgetStateProperty.resolveWith(
                                        (_) => scheme.primaryContainer),
                                columns: const [
                                  DataColumn(label: Text('Hab.')),
                                  DataColumn(label: Text('Tipo')),
                                  DataColumn(label: Text('Huésped')),
                                  DataColumn(label: Text('Modalidad')),
                                  DataColumn(label: Text('Estado')),
                                  DataColumn(label: Text('Entrada')),
                                  DataColumn(label: Text('Salida')),
                                  DataColumn(label: Text('Cobrado turno')),
                                  DataColumn(label: Text('Método de pago')),
                                  DataColumn(label: Text('Pendiente')),
                                  DataColumn(label: Text('Pago')),
                                ],
                                rows: items.map((r) {
                                  final pendiente = r.saldoPendiente > 0.005;
                                  final metodos = metodosDe(r.reservaId);
                                  final pagos =
                                      pagosPorReserva[r.reservaId] ?? const [];
                                  return DataRow(cells: [
                                    DataCell(Text(r.habitacionNumero)),
                                    DataCell(Text(r.habitacionTipo)),
                                    DataCell(Text(r.huespedNombre)),
                                    DataCell(Text(r.modalidadLabel)),
                                    DataCell(Text(r.estadoLabel)),
                                    DataCell(Text(_fmtDateTime(
                                        r.horaEntrada ?? r.fechaInicio))),
                                    DataCell(Text(_fmtDate(r.fechaFin))),
                                    DataCell(Text(r.totalCobradoTurno > 0
                                        ? '\$${r.totalCobradoTurno.toStringAsFixed(0)}'
                                        : '-')),
                                    DataCell(Text(metodos.isEmpty
                                        ? '-'
                                        : metodos.join(' / '))),
                                    DataCell(Text(
                                      pendiente
                                          ? '\$${r.saldoPendiente.toStringAsFixed(0)}'
                                          : '-',
                                      style: pendiente
                                          ? TextStyle(
                                              color: scheme.tertiary,
                                              fontWeight: FontWeight.w600)
                                          : null,
                                    )),
                                    DataCell(
                                      TextButton.icon(
                                        onPressed: () => showDialog<void>(
                                          context: context,
                                          builder: (_) => _DetallePagosDialog(
                                            reserva: r,
                                            pagos: pagos,
                                          ),
                                        ),
                                        icon: const Icon(
                                            Icons.receipt_long_outlined,
                                            size: 18),
                                        label: Text(pagos.isEmpty
                                            ? 'Ver'
                                            : 'Ver (${pagos.length})'),
                                      ),
                                    ),
                                  ]);
                                }).toList(),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

DateTime? _parseDate(String? v) {
  if (v == null || v.isEmpty) return null;
  return DateTime.tryParse(v)?.toLocal();
}

String _fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String _fmtDateTime(DateTime d) =>
    '${_fmtDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Detalle de los cobros registrados en el turno para una venta (reserva).
class _DetallePagosDialog extends StatelessWidget {
  const _DetallePagosDialog({
    required this.reserva,
    required this.pagos,
  });

  final ReservaTurnoResumen reserva;
  final List<PagoTurnoResumen> pagos;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = pagos.fold<double>(0, (s, p) => s + p.monto);
    final pendiente = reserva.saldoPendiente;

    return AlertDialog(
      title: Text('Pagos · Hab. ${reserva.habitacionNumero}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${reserva.huespedNombre} · ${reserva.modalidadLabel} · '
                '${reserva.estadoLabel}',
                style: TextStyle(
                  fontSize: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Cobrado en turno: '
                '\$${reserva.totalCobradoTurno.toStringAsFixed(0)}'
                '${pendiente > 0.005 ? ' · Pendiente: \$${pendiente.toStringAsFixed(0)}' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              const Text('Detalle de cobros',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              if (pagos.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No hay pagos registrados para esta venta en este turno.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                )
              else ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columnSpacing: 16,
                    headingRowColor: WidgetStateProperty.resolveWith(
                        (_) => scheme.primaryContainer),
                    columns: const [
                      DataColumn(label: Text('Hora')),
                      DataColumn(label: Text('Método de pago')),
                      DataColumn(label: Text('Monto')),
                      DataColumn(label: Text('Referencia')),
                    ],
                    rows: pagos.map((p) {
                      final referencia =
                          (p.referencia == null || p.referencia!.trim().isEmpty)
                              ? '-'
                              : p.referencia!;
                      return DataRow(cells: [
                        DataCell(Text(p.creadoEn == null
                            ? '-'
                            : _fmtDateTime(p.creadoEn!))),
                        DataCell(Text(MetodoPago.nombreDe(p.metodo))),
                        DataCell(Text('\$${p.monto.toStringAsFixed(0)}')),
                        DataCell(SelectableText(referencia)),
                      ]);
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${pagos.length} pago(s) · Total: \$${total.toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
