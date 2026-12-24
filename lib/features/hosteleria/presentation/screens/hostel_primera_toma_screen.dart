/// Primera toma del sistema de Hostelería.
///
/// Permite a un administrador cargar manualmente el estado inicial del
/// módulo al abrirlo por primera vez:
/// - estado operativo de cada habitación (libre / aseo / mantenimiento /
///   ocupada),
/// - nombre de referencia del huésped para las ocupadas (solo referencia, no
///   se registra en hosteleria_huespedes),
/// - fecha de entrada y salida para las ocupadas,
/// - saldo inicial a favor o deuda por habitación.
///
/// Solo accesible para usuarios administradores.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/habitacion_models.dart';
import '../../../../core/models/usuario.dart';
import '../../data/hosteleria_providers.dart';
import '../../data/hostel_session.dart';

/// Pantalla de primera toma del sistema.
///
/// Se protege con [usuario.esAdmin]; si el usuario logueado no es
/// administrador, la pantalla muestra un mensaje y no permite guardar.
class HostelPrimeraTomaScreen extends ConsumerStatefulWidget {
  const HostelPrimeraTomaScreen({super.key});

  @override
  ConsumerState<HostelPrimeraTomaScreen> createState() =>
      _HostelPrimeraTomaScreenState();
}

class _HostelPrimeraTomaScreenState
    extends ConsumerState<HostelPrimeraTomaScreen> {
  bool _guardando = false;
  String? _error;

  /// Ítems de la primera toma, uno por habitación.
  late List<AperturaInicialItem> _items;

  @override
  void initState() {
    super.initState();
    _items = const <AperturaInicialItem>[];
  }

  void _setError(String? e) => setState(() => _error = e);

  /// Actualiza un ítem de la lista (se llama desde cada fila al editar).
  void _actualizarItem(int index, AperturaInicialItem siguiente) {
    setState(() => _items[index] = siguiente);
  }

  @override
  Widget build(BuildContext context) {
    final sesion = ref.watch(hostelSessionProvider);
    final usuario = sesion?.usuario;
    final esAdmin = usuario?.esAdmin ?? false;

    final estadoAsync = ref.watch(hostelEstadoProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Primera toma del sistema'),
        centerTitle: false,
      ),
      body: estadoAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline,
                  size: 60, color: Color(0xFFEF5350)),
              const SizedBox(height: 12),
              SelectableText('Error cargando habitaciones: $e',
                  style: const TextStyle(fontSize: 14)),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => ref.invalidate(hostelEstadoProvider),
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
        data: (estado) {
          if (_items.isEmpty) {
            _items = estado.habitaciones
                .map((h) => AperturaInicialItem(
                      habitacionId: h.id,
                      numero: h.numero,
                      tipo: h.tipo,
                      estadoActual: h.estado,
                      estadoOperativo: h.estado,
                    ))
                .toList();
          }

          if (!esAdmin) {
            return _vistaBloqueada(context, usuario);
          }

          return SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_error != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      color: Theme.of(context)
                          .colorScheme
                          .error
                          .withValues(alpha: 0.12),
                      child: SelectableText(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const Text(
                    'Carga inicial de habitaciones',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Marca el estado de cada habitación. Si está ocupada, '
                    'escribe el nombre de referencia del huésped (solo '
                    'referencia, no se registra en la tabla de huéspedes), '
                    'las fechas de entrada/salida y un saldo inicial a favor '
                    'o deuda si aplica.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ..._items.asMap().entries.map((entry) {
                    final i = entry.key;
                    final item = entry.value;
                    return _FilaHabitacion(
                      key: ValueKey(item.habitacionId),
                      item: item,
                      onCambio: (siguiente) => _actualizarItem(i, siguiente),
                    );
                  }).toList(),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _guardando ? null : () => _guardar(context),
                      icon: _guardando
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.save, size: 18),
                      label: Text(_guardando
                          ? 'Guardando...'
                          : 'Guardar primera toma del sistema'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _vistaBloqueada(BuildContext context, Usuario? usuario) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.lock_outline, size: 70, color: Color(0xFF9E9E9E)),
          const SizedBox(height: 16),
          const Text(
            'Solo administradores',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            'La primera toma del sistema solo puede realizarse por un '
            'usuario con rol administrador. Sesión actual: '
            '${usuario?.nombre ?? '—'}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          if (usuario == null)
            FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.logout),
              label: const Text('Cambiar de usuario'),
            ),
        ],
      ),
    );
  }

  Future<void> _guardar(BuildContext context) async {
    final sesion = ref.read(hostelSessionProvider);
    final usuario = sesion?.usuario;
    if (usuario == null) {
      _setError('No hay sesión iniciada.');
      return;
    }
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) {
      _setError('Base de datos no disponible.');
      return;
    }

    // Validaciones básicas.
    for (final item in _items) {
      if (item.estadoOperativo == 'ocupada') {
        final nombre = (item.huespedReferencia ?? '').trim();
        if (nombre.isEmpty) {
          _setError(
              'La habitación ${item.numero} está ocupada sin nombre de referencia.');
          return;
        }
        if (item.fechaEntrada == null) {
          _setError(
              'La habitación ${item.numero} está ocupada sin fecha de entrada.');
          return;
        }
      }
      if (item.tipoSaldo != TipoSaldoApertura.ninguno && item.montoSaldo <= 0) {
        _setError('La habitación ${item.numero} tiene saldo sin monto.');
        return;
      }
    }

    setState(() {
      _guardando = true;
      _error = null;
    });

    try {
      await repo.guardarAperturaInicial(_items, usuario.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Primera toma del sistema guardada correctamente.'),
          backgroundColor: Color(0xFF4CAF50),
        ),
      );
      ref.invalidate(hostelEstadoProvider);
      setState(() => _guardando = false);
    } catch (e) {
      if (!context.mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo guardar: $e';
      });
    }
  }
}

/// Fila editable de una habitación dentro de la primera toma.
///
/// Maneja sus propios controllers de texto para no perder el foco al hacer
/// scroll o al actualizar la lista padre.
class _FilaHabitacion extends StatefulWidget {
  const _FilaHabitacion({
    super.key,
    required this.item,
    required this.onCambio,
  });

  final AperturaInicialItem item;
  final ValueChanged<AperturaInicialItem> onCambio;

  @override
  State<_FilaHabitacion> createState() => _FilaHabitacionState();
}

class _FilaHabitacionState extends State<_FilaHabitacion> {
  late final TextEditingController _nombreCtrl;
  late final TextEditingController _montoCtrl;
  late final TextEditingController _fechaEntradaCtrl;
  late final TextEditingController _fechaSalidaCtrl;

  @override
  void initState() {
    super.initState();
    _nombreCtrl = TextEditingController(text: widget.item.huespedReferencia);
    _montoCtrl = TextEditingController(
      text: widget.item.montoSaldo.toStringAsFixed(0),
    );
    _fechaEntradaCtrl = TextEditingController(
      text: widget.item.fechaEntrada == null
          ? ''
          : '${widget.item.fechaEntrada!.day.toString().padLeft(2, '0')}/${widget.item.fechaEntrada!.month.toString().padLeft(2, '0')}/${widget.item.fechaEntrada!.year}',
    );
    _fechaSalidaCtrl = TextEditingController(
      text: widget.item.fechaSalida == null
          ? ''
          : '${widget.item.fechaSalida!.day.toString().padLeft(2, '0')}/${widget.item.fechaSalida!.month.toString().padLeft(2, '0')}/${widget.item.fechaSalida!.year}',
    );
  }

  @override
  void didUpdateWidget(_FilaHabitacion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.item.huespedReferencia != oldWidget.item.huespedReferencia &&
        _nombreCtrl.text != widget.item.huespedReferencia) {
      _nombreCtrl.text = widget.item.huespedReferencia ?? '';
    }
    if (widget.item.montoSaldo != oldWidget.item.montoSaldo) {
      _montoCtrl.text = widget.item.montoSaldo.toStringAsFixed(0);
    }
    if (widget.item.fechaEntrada != oldWidget.item.fechaEntrada) {
      _fechaEntradaCtrl.text = widget.item.fechaEntrada == null
          ? ''
          : '${widget.item.fechaEntrada!.day.toString().padLeft(2, '0')}/${widget.item.fechaEntrada!.month.toString().padLeft(2, '0')}/${widget.item.fechaEntrada!.year}';
    }
    if (widget.item.fechaSalida != oldWidget.item.fechaSalida) {
      _fechaSalidaCtrl.text = widget.item.fechaSalida == null
          ? ''
          : '${widget.item.fechaSalida!.day.toString().padLeft(2, '0')}/${widget.item.fechaSalida!.month.toString().padLeft(2, '0')}/${widget.item.fechaSalida!.year}';
    }
  }

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _montoCtrl.dispose();
    _fechaEntradaCtrl.dispose();
    _fechaSalidaCtrl.dispose();
    super.dispose();
  }

  bool get _ocupado => widget.item.estadoOperativo == 'ocupada';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _colorEstado(widget.item.estadoOperativo, scheme)
                        .withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    widget.item.numero,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _colorEstado(widget.item.estadoOperativo, scheme),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Habitación ${widget.item.numero}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (widget.item.tipo != null &&
                          widget.item.tipo!.isNotEmpty)
                        Text(
                          widget.item.tipo!,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                _EstadoDropdown(
                  valor: widget.item.estadoOperativo,
                  opcionOcupada: true,
                  onCambiado: (v) {
                    var siguiente = widget.item.copyWith(estadoOperativo: v);
                    if (v != 'ocupada') {
                      siguiente = siguiente.copyWith(
                        huespedReferencia: null,
                        tipoSaldo: TipoSaldoApertura.ninguno,
                        fechaEntrada: null,
                        fechaSalida: null,
                      );
                      _nombreCtrl.clear();
                      _montoCtrl.text = '0';
                      _fechaEntradaCtrl.clear();
                      _fechaSalidaCtrl.clear();
                    }
                    widget.onCambio(siguiente);
                  },
                ),
              ],
            ),
            const Divider(height: 24),
            if (_ocupado) ...[
              // Nombre de referencia
              TextField(
                controller: _nombreCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nombre de referencia del huésped',
                  hintText: 'Ej. Juan Pérez',
                  isDense: true,
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                onChanged: (v) {
                  widget.onCambio(widget.item.copyWith(
                    huespedReferencia: v,
                  ));
                },
              ),
              const SizedBox(height: 12),
              // Fechas de entrada y salida lado a lado
              Row(
                children: [
                  Expanded(
                    child: _FechaField(
                      label: 'Fecha de entrada',
                      controller: _fechaEntradaCtrl,
                      onSeleccionada: (d) {
                        widget.onCambio(widget.item.copyWith(
                          fechaEntrada: d,
                        ));
                      },
                      context: context,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _FechaField(
                      label: 'Fecha de salida',
                      controller: _fechaSalidaCtrl,
                      onSeleccionada: (d) {
                        widget.onCambio(widget.item.copyWith(
                          fechaSalida: d,
                        ));
                      },
                      context: context,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            // Saldo (siempre visible, pero solo editable si tiene tipo)
            _SaldoControl(
              item: widget.item,
              montoCtrl: _montoCtrl,
              onCambiado: (tipo, monto) {
                widget.onCambio(widget.item.copyWith(
                  tipoSaldo: tipo,
                  montoSaldo: monto,
                ));
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Dropdown de estado operativo de la habitación.
class _EstadoDropdown extends StatelessWidget {
  const _EstadoDropdown({
    required this.valor,
    required this.opcionOcupada,
    required this.onCambiado,
  });

  final String valor;
  final bool opcionOcupada;
  final ValueChanged<String> onCambiado;

  @override
  Widget build(BuildContext context) {
    final opciones = <String>[
      EstadoHabitacion.libre,
      EstadoHabitacion.aseo,
      EstadoHabitacion.mantenimiento,
      if (opcionOcupada) 'ocupada',
    ];
    return DropdownButton<String>(
      value: opciones.contains(valor) ? valor : EstadoHabitacion.libre,
      items: opciones
          .map((e) => DropdownMenuItem(
                value: e,
                child: Text(EstadoHabitacion.label(e)),
              ))
          .toList(),
      onChanged: (v) {
        if (v != null) onCambiado(v);
      },
    );
  }
}

/// Campo de fecha con selector de calendario.
class _FechaField extends StatelessWidget {
  const _FechaField({
    required this.label,
    required this.controller,
    required this.onSeleccionada,
    required this.context,
  });

  final String label;
  final TextEditingController controller;
  final void Function(DateTime) onSeleccionada;
  final BuildContext context;

  void _abrirPicker() {
    final ahora = DateTime.now();
    showDatePicker(
      context: context,
      initialDate: ahora,
      firstDate: DateTime(ahora.year - 5),
      lastDate: DateTime(ahora.year + 5),
    ).then((seleccionada) {
      if (seleccionada != null && context.mounted) {
        onSeleccionada(seleccionada);
        controller.text =
            '${seleccionada.day.toString().padLeft(2, '0')}/${seleccionada.month.toString().padLeft(2, '0')}/${seleccionada.year}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        suffixIcon: IconButton(
          icon: const Icon(Icons.calendar_today, size: 18),
          onPressed: _abrirPicker,
        ),
      ),
      readOnly: true,
      onTap: _abrirPicker,
    );
  }
}

/// Control de tipo de saldo + monto.
class _SaldoControl extends StatelessWidget {
  const _SaldoControl({
    required this.item,
    required this.montoCtrl,
    required this.onCambiado,
  });

  final AperturaInicialItem item;
  final TextEditingController montoCtrl;
  final void Function(TipoSaldoApertura, double) onCambiado;

  @override
  Widget build(BuildContext context) {
    const opciones = TipoSaldoApertura.values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButton<TipoSaldoApertura>(
          value: item.tipoSaldo,
          items: opciones
              .map((e) => DropdownMenuItem(
                    value: e,
                    child: Text(e.label),
                  ))
              .toList(),
          onChanged: (v) {
            if (v == null) return;
            final monto =
                v == TipoSaldoApertura.ninguno ? 0.0 : item.montoSaldo;
            montoCtrl.text = monto.toStringAsFixed(0);
            onCambiado(v, monto);
          },
        ),
        if (item.tipoSaldo != TipoSaldoApertura.ninguno) ...[
          const SizedBox(height: 6),
          SizedBox(
            width: 120,
            child: TextField(
              controller: montoCtrl,
              decoration: const InputDecoration(
                labelText: 'Monto',
                isDense: true,
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              ),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (v) {
                final m = double.tryParse(v.replaceAll(',', '.')) ?? 0;
                onCambiado(item.tipoSaldo, m);
              },
            ),
          ),
        ],
      ],
    );
  }
}

Color _colorEstado(String estado, ColorScheme scheme) => switch (estado) {
      'ocupada' => const Color(0xFF4CAF50),
      EstadoHabitacion.aseo => const Color(0xFF9C27B0),
      EstadoHabitacion.mantenimiento => scheme.onSurfaceVariant,
      _ => scheme.primary,
    };
