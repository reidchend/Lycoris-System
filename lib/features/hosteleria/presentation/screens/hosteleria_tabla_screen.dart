/// Vista tipo hoja de cálculo del grid de habitaciones.
///
/// Una fila por habitación activa con las columnas:
/// número, tipo, entrada, salida, huésped, saldo/deuda y observaciones.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/habitacion_models.dart';
import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/hosteleria_providers.dart';

/// Vista tipo hoja de cálculo del grid de habitaciones.
class HosteleriaTablaScreen extends ConsumerWidget {
  const HosteleriaTablaScreen({super.key});

  static const _flexNumero = 1;
  static const _flexTipo = 11;
  static const _flexEntrada = 8;
  static const _flexSalida = 8;
  static const _flexHuesped = 16;
  static const _flexSaldo = 11;
  static const _flexObservaciones = 16;

  String _fecha(DateTime? f) =>
      f == null ? '—' : '${f.day.toString().padLeft(2, '0')}/${f.month.toString().padLeft(2, '0')}/${f.year}';

  static Color _colorEstadoHabitacion(String estado, bool ocupada) {
    return switch (estado) {
      'ocupada' => const Color(0xFF4CAF50),
      EstadoHabitacion.aseo => const Color(0xFF9C27B0),
      EstadoHabitacion.mantenimiento => const Color(0xFFF57C00),
      _ => const Color(0xFF7C4DFF),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final estadoAsync = ref.watch(hostelEstadoProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Habitaciones — vista tabla'),
        centerTitle: false,
      ),
      body: estadoAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 60, color: Color(0xFFEF5350)),
              const SizedBox(height: 12),
              SelectableText('Error cargando habitaciones: $e', style: const TextStyle(fontSize: 14)),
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
          final lista = estado.habitaciones;
          if (lista.isEmpty) {
            return const Center(child: Text('No hay habitaciones activas.'));
          }
          return Column(
            children: [
              _encabezado(context, scheme),
              Expanded(
                child: ListView.builder(
                  itemCount: lista.length,
                  itemBuilder: (context, i) => _fila(context, lista[i], estado, scheme),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _encabezado(BuildContext context, ColorScheme scheme) {
    final celdas = <String, int>{
      'Número': _flexNumero,
      'Tipo': _flexTipo,
      'Entrada': _flexEntrada,
      'Salida': _flexSalida,
      'Huésped': _flexHuesped,
      'Saldo / Deuda': _flexSaldo,
      'Observaciones': _flexObservaciones,
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        border: Border(
          bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
        ),
      ),
      child: Row(
        children: celdas.entries.map((e) => _celdaEncabezado(e.key, e.value, scheme)).toList(),
      ),
    );
  }

  Widget _celdaEncabezado(String texto, int flex, ColorScheme scheme) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          texto,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 12,
            color: scheme.onSurface,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  Widget _fila(BuildContext context, Habitacion hab, HostelEstado estado, ColorScheme scheme) {
    final reserva = estado.reservasPorHabitacion[hab.id];
    final ocupada = reserva != null && reserva.estado == HostelReservaEstado.ocupada;
    final deuda = reserva == null ? 0.0 : (estado.deudaPorReserva[reserva.id] ?? 0.0);
    final favor = reserva == null ? 0.0 : (estado.saldoAFavorPorReserva[reserva.id] ?? 0.0);
    final notas = reserva?.notas ?? hab.estadoNotas ?? '';

    final colorEstado = _colorEstadoHabitacion(hab.estado, ocupada);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colorEstado.withValues(alpha: 0.06),
        border: Border(
          bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.25)),
          left: BorderSide(color: colorEstado, width: 4),
        ),
      ),
      child: InkWell(
        onTap: () {
          // Fila de solo lectura.
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          child: Row(
            children: [
              Expanded(
                flex: _flexNumero,
                child: _celdaTexto(
                  '${hab.numero}${ocupada ? '  ●' : ''}',
                  color: colorEstado,
                  bold: true,
                  scheme: scheme,
                ),
              ),
              Expanded(
                flex: _flexTipo,
                child: _celdaTexto(hab.tipo ?? '—', scheme: scheme),
              ),
              Expanded(
                flex: _flexEntrada,
                child: _celdaTexto(_fecha(reserva?.fechaIngreso), scheme: scheme),
              ),
              Expanded(
                flex: _flexSalida,
                child: _celdaTexto(_fecha(reserva?.fechaSalida), scheme: scheme),
              ),
              Expanded(
                flex: _flexHuesped,
                child: _celdaTexto(reserva?.huespedNombre ?? '—', scheme: scheme),
              ),
              Expanded(
                flex: _flexSaldo,
                child: _celdaSaldo(deuda, favor, scheme),
              ),
              Expanded(
                flex: _flexObservaciones,
                child: _celdaTexto(notas.isEmpty ? '—' : notas, scheme: scheme, softWrap: false),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _celdaSaldo(double deuda, double favor, ColorScheme scheme) {
    final texto = deuda > 0.005
        ? 'Deuda ${formatoMoneda(deuda)}'
        : favor > 0.005
            ? 'A favor ${formatoMoneda(favor)}'
            : '—';
    final color = deuda > 0.005 ? scheme.error : favor > 0.005 ? const Color(0xFF2E7D32) : scheme.onSurfaceVariant;
    return _celdaTexto(texto, color: color, bold: deuda > 0.005 || favor > 0.005, scheme: scheme, softWrap: false);
  }

  Widget _celdaTexto(String texto, {Color? color, bool bold = false, required ColorScheme scheme, bool softWrap = true}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: color ?? scheme.onSurface,
        ),
        overflow: softWrap ? TextOverflow.ellipsis : TextOverflow.clip,
        softWrap: softWrap,
        maxLines: 1,
      ),
    );
  }
}
