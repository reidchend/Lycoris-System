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
    required this.onVerActivos,
    this.deudaPendiente,
    this.saldoAFavor,
    this.reservaPaga = false,
    this.consumoPos = false,
  });

  final Habitacion habitacion;
  final HostelReserva? reserva;
  final VoidCallback onTap;
  final ValueChanged<({Habitacion habitacion, String estado})> onCambiarEstado;

  /// Clic derecho (o mantener presionado): abre la lista de activos de la
  /// habitación (módulo Inventario de Activos, vinculado por ubicación).
  final VoidCallback onVerActivos;

  /// Monto pendiente de cobro, si la estancia tiene una deuda abierta.
  final double? deudaPendiente;

  /// Saldo a favor pendiente del huésped de esta estancia, para mostrar en la
  /// tarjeta de forma paralela a la deuda.
  final double? saldoAFavor;

  /// La reserva ya fue pagada por adelantado ("dejar reserva paga").
  final bool reservaPaga;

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
    final color = visual.color;
    final restantes = visual.minutosRestantes;
    final info = [widget.habitacion.piso, widget.habitacion.tipo]
        .whereType<String>()
        .join(' · ');

    final tieneDeuda = widget.deudaPendiente != null;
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
                onSecondaryTap: widget.onVerActivos,
                onLongPress: widget.onVerActivos,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  decoration: BoxDecoration(
                    color: _fondoEstado(
                      esOscuro: esOscuro,
                      scheme: scheme,
                      color: estadiaVencida
                          ? colorVencida
                          : tieneDeuda
                              ? colorDeuda
                              : visual.label != 'Disponible'
                                  ? color
                                  : null,
                    ),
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
                        // Número de la habitación (discreto; el color del borde
                        // ya comunica el estado operativo).
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: catColor.withValues(alpha: 0.75),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                blurRadius: 6,
                                color: catColor.withValues(alpha: 0.30),
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            widget.habitacion.numero,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Nombre del huésped / estado libre: protagonista de la
                        // tarjeta (el color del borde ya indica el estado).
                        Tooltip(
                          message: _ocupantesTooltip() ?? '',
                          child: Text(
                            _personasLabel(),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: widget.reserva != null
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: tinta,
                            ),
                          ),
                        ),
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
                        if (widget.reservaPaga) ...[
                          const SizedBox(height: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.green.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                  color: Colors.green.withValues(alpha: 0.45)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.check_circle,
                                    size: 11, color: colorFavor),
                                const SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                    'Reserva paga',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: colorFavor,
                                    ),
                                  ),
                                ),
                              ],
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
                              Icon(Icons.error_outline,
                                  size: 12, color: scheme.error),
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
                              Icon(Icons.logout,
                                  size: 12, color: appColor(context, 'info')),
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
                        if (widget.reserva?.colchonAdicional == true) ...[
                          const SizedBox(height: 5),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.bed,
                                  size: 12,
                                  color: appColor(context, 'warning')),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  'Colchón adicional',
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: appColor(context, 'warning'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (restantes != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            restantes < 0
                                ? 'OP vencida'
                                : 'OP · $restantes min',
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

  /// Tinte opaco y limpio del color de estado para el fondo de la tarjeta.
  ///
  /// Usa [Color.lerp] sobre una base limpia (blanco en tema claro,
  /// [ColorScheme.surface] en oscuro) en vez de transparencia, para que el
  /// color se vea definido y no se mezcle con el fondo de detrás (lo que
  /// producía tonos mostaza/apagados).
  static Color _fondoEstado({
    required bool esOscuro,
    required ColorScheme scheme,
    required Color? color,
  }) {
    if (color == null) return scheme.surface;
    final base = esOscuro ? scheme.surface : Colors.white;
    final t = esOscuro ? 0.32 : 0.16;
    return Color.lerp(base, color, t)!;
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
