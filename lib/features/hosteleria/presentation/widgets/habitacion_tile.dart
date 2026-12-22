import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formato_moneda.dart';
import 'habitacion_estado.dart';

/// Tarjeta individual del grid de habitaciones.
///
/// Estilo heredado de [CategoriaCard] (módulo inventario): card blanca con
/// borde inferior del color del estado (3 px), avatar circular con el número
/// de la habitación, hover con escala 1.05 y sombra sutil. Se conserva la
/// regla de colores por estado de habitación y toda la información operativa
/// (deuda, OP, sale hoy, personas, grupo, consumo POS).
class HabitacionTile extends StatefulWidget {
  const HabitacionTile({
    super.key,
    required this.habitacion,
    required this.reserva,
    required this.onTap,
    required this.onCambiarEstado,
    required this.onVerCuentas,
    this.deudaPendiente,
    this.saldoAFavor,
    this.consumoPos = false,
  });

  final Habitacion habitacion;
  final HostelReserva? reserva;
  final VoidCallback onTap;
  final ValueChanged<({Habitacion habitacion, String estado})> onCambiarEstado;

  /// Clic derecho (o mantener presionado): abre la cuenta del titular.
  final VoidCallback onVerCuentas;

  /// Monto pendiente de cobro, si la estancia tiene una deuda abierta.
  final double? deudaPendiente;

  /// Saldo a favor pendiente del huésped de esta estancia, para mostrar en la
  /// tarjeta de forma paralela a la deuda.
  final double? saldoAFavor;

  /// Hay una comanda POS abierta para esta habitación: el huésped está
  /// consumiendo en el restaurante.
  final bool consumoPos;

  @override
  State<HabitacionTile> createState() => _HabitacionTileState();
}

class _HabitacionTileState extends State<HabitacionTile> {
  double _scale = 1.0;
  double _rotate = 0.0;

  void _onEnter(bool entered) {
    setState(() {
      _scale = entered ? 1.05 : 1.0;
      _rotate = entered ? 0.02 : 0.0;
    });
  }

  String _personasLabel() {
    final r = widget.reserva;
    if (r != null) {
      final nombre = r.huespedNombre?.trim() ?? '';
      if (nombre.isNotEmpty) return nombre;
      if (r.estado == HostelReservaEstado.ocupada) {
        final alojadas = r.personasAlojadas;
        if (alojadas != null && alojadas > 0) {
          return '$alojadas ${alojadas == 1 ? 'hospedado' : 'hospedados'}';
        }
        return 'Ocupada';
      }
    }
    final cap = widget.habitacion.maxPersonas;
    return '$cap ${cap == 1 ? 'persona' : 'personas'}';
  }

  String? _ocupantesTooltip() {
    final r = widget.reserva;
    if (r == null) return null;
    final alojadas = r.personasAlojadas;
    if (alojadas != null && alojadas > 0) {
      return '$alojadas ${alojadas == 1 ? 'hospedado' : 'hospedados'}';
    }
    return null;
  }

  bool _esDiaDeSalida() {
    final r = widget.reserva;
    if (r == null || r.estado != HostelReservaEstado.ocupada) return false;
    if (r.esPorHoras) return false;
    final ahora = DateTime.now();
    final salida =
        DateTime(r.fechaSalida.year, r.fechaSalida.month, r.fechaSalida.day);
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    return salida == hoy;
  }

  /// La fecha de salida ya pasó: el huésped debió salir y aún no lo hizo.
  bool _estadiaVencida() {
    final r = widget.reserva;
    if (r == null || r.estado != HostelReservaEstado.ocupada) return false;
    if (r.esPorHoras) return false;
    final ahora = DateTime.now();
    final salida =
        DateTime(r.fechaSalida.year, r.fechaSalida.month, r.fechaSalida.day);
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    return salida.isBefore(hoy);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final esOscuro = Theme.of(context).brightness == Brightness.dark;
    final visual = estadoVisualHabitacion(
      context,
      widget.habitacion,
      widget.reserva,
      deudaPendiente: widget.deudaPendiente != null,
    );
    final label = visual.label;
    final color = visual.color;
    final restantes = visual.minutosRestantes;
    final info =
        [widget.habitacion.piso, widget.habitacion.tipo]
            .whereType<String>()
            .join(' · ');

    final tieneDeuda = widget.deudaPendiente != null;
    final tieneFavor = widget.saldoAFavor != null;
    final estadiaVencida = _estadiaVencida();
    final colorDeuda = appColor(context, 'deuda');
    final colorFavor = appColor(context, 'success');
    final colorVencida = scheme.error;
    final tinta = scheme.onSurface;
    final tintaSuave = scheme.onSurfaceVariant;

    final nombreGrupo = widget.reserva?.grupoNombre;
    final hayGrupo = nombreGrupo != null && nombreGrupo.isNotEmpty;
    final colorHex = widget.reserva?.grupoColor;
    final colorGrupo = colorHex != null && colorHex.isNotEmpty
        ? Color(int.parse('0xFF${colorHex.replaceFirst('#', '')}'))
        : _colorDeGrupo(nombreGrupo ?? '');

    final catColor = color;

    return MouseRegion(
      onEnter: (_) => _onEnter(true),
      onExit: (_) => _onEnter(false),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        child: AnimatedRotation(
          turns: _rotate,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          child: Stack(
            children: [
              InkWell(
                onTap: widget.onTap,
                onSecondaryTap: widget.onVerCuentas,
                onLongPress: widget.onVerCuentas,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    color: estadiaVencida
                        ? Color.alphaBlend(
                            colorVencida.withValues(
                                alpha: esOscuro ? 0.28 : 0.50),
                            scheme.surfaceContainer,
                          )
                        : tieneDeuda
                            ? Color.alphaBlend(
                                colorDeuda.withValues(
                                    alpha: esOscuro ? 0.28 : 0.50),
                                scheme.surfaceContainer,
                              )
                            : visual.label != 'Disponible'
                                ? Color.alphaBlend(
                                    catColor.withValues(
                                        alpha: esOscuro ? 0.08 : 0.10),
                                    scheme.surfaceContainer,
                                  )
                                : scheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border(
                      bottom: BorderSide(
                        color: estadiaVencida
                            ? colorVencida.withValues(alpha: 0.90)
                            : tieneDeuda
                                ? colorDeuda.withValues(alpha: 0.90)
                                : catColor.withValues(alpha: 0.90),
                        width: 3,
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        blurRadius: _scale > 1 ? 15 : 0,
                        color: catColor.withValues(alpha: 0.2),
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(10),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                      // Avatar circular con el número de la habitación.
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: catColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              blurRadius: 8,
                              color: catColor.withValues(alpha: 0.35),
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          widget.habitacion.numero,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      // Etiqueta de estado con el color del estado.
                      Text(
                        label.toUpperCase(),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: tieneDeuda ? colorDeuda : catColor,
                        ),
                      ),
                      if (tieneDeuda) ...[
                        const SizedBox(height: 4),
                        Text(
                          'por pagar',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w600,
                            color: colorDeuda,
                          ),
                        ),
                      ],
                      if (restantes != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          restantes < 0 ? 'OP vencida' : 'OP · $restantes min',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: restantes < 0 ? scheme.error : catColor,
                          ),
                        ),
                      ],
                      if (info.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          info.toUpperCase(),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            color: tintaSuave,
                          ),
                        ),
                      ],
                      if (widget.deudaPendiente != null) ...[
                        const SizedBox(height: 5),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.receipt_long_outlined,
                                size: 12, color: scheme.error),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                formatoMoneda(widget.deudaPendiente!),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.redAccent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (widget.saldoAFavor != null) ...[
                        const SizedBox(height: 5),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.account_balance_wallet_outlined,
                                size: 12, color: colorFavor),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                formatoMoneda(widget.saldoAFavor!),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.green,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (_estadiaVencida()) ...[
                        const SizedBox(height: 5),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.error_outline, size: 12,
                                color: scheme.error),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                'Estadía vencida',
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else if (_esDiaDeSalida()) ...[
                        const SizedBox(height: 5),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.logout, size: 12,
                                color: appColor(context, 'info')),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                'Sale hoy',
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: appColor(context, 'info'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (!hayGrupo) ...[
                        const SizedBox(height: 8),
                        Tooltip(
                          message: _ocupantesTooltip() ?? '',
                          child: Text(
                            _personasLabel(),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: widget.reserva != null
                                  ? FontWeight.w600
                                  : null,
                              color: tinta,
                            ),
                          ),
                        ),
                      ],
                      // Espacio reservado para la franja inferior del grupo
                      // para que no tape el contenido (ej. "Sale hoy").
                      if (hayGrupo)
                        const SizedBox(height: 32),
                    ],
                  ),
                ),
              ),
            ),
              // Franja inferior de borde a borde con el color del grupo:
              // nombre del cliente a la izquierda y etiqueta del grupo a la
              // derecha. Sin grupo no se muestra.
              if (hayGrupo)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 28,
                    color: colorGrupo,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Tooltip(
                      message: _ocupantesTooltip() ?? '',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.people_outline,
                            size: 12,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _personasLabel(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                nombreGrupo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // Indicador de consumo POS (restaurante).
              if (widget.consumoPos)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Tooltip(
                    message:
                        'El huésped está consumiendo en el restaurante (POS)',
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: const Color(0xFF00695C),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(
                        Icons.restaurant,
                        size: 12,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              // Menú para cambiar el estado de la habitación.
              Positioned(
                top: 8,
                right: 32,
                child: PopupMenuButton<String>(
                  tooltip: 'Cambiar estado de la habitación',
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (estado) {
                    if (estado == widget.habitacion.estado) return;
                    widget.onCambiarEstado(
                        (habitacion: widget.habitacion, estado: estado));
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem<String>(
                      enabled: false,
                      height: 30,
                      child: Text(
                        'ESTADO',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    _itemEstado(context, EstadoHabitacion.libre, 'Disponible',
                        Icons.check_circle_outline),
                    _itemEstado(context, EstadoHabitacion.aseo,
                        'Aseo / limpieza', Icons.cleaning_services_outlined),
                    _itemEstado(context, EstadoHabitacion.mantenimiento,
                        'Mantenimiento', Icons.build_outlined),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Color determinístico y diferenciable por grupo. Dos grupos distintos
  /// usan colores distintos para que se distingan visualmente en el grid.
  static Color _colorDeGrupo(String nombre) {
    final colores = <Color>[
      const Color(0xFF4CAF50),
      const Color(0xFF2196F3),
      const Color(0xFF9C27B0),
      const Color(0xFFFF9800),
      const Color(0xFF009688),
      const Color(0xFF795548),
      const Color(0xFF607D8B),
      const Color(0xFFE91E63),
      const Color(0xFF9C27B0),
      const Color(0xFF00BCD4),
    ];
    return colores[nombre.hashCode.abs() % colores.length];
  }

  PopupMenuItem<String> _itemEstado(
      BuildContext context, String value, String label, IconData icon) {
    final activo = widget.habitacion.estado == value;
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: activo ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: activo ? FontWeight.w600 : FontWeight.normal,
                color: activo ? scheme.primary : scheme.onSurface,
              ),
            ),
          ),
          if (activo) Icon(Icons.check, size: 16, color: scheme.primary),
        ],
      ),
    );
  }
}
