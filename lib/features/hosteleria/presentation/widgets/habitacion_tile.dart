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
/// (deuda, saldo a favor, OP, sale hoy, personas, grupo, consumo POS).
///
/// Mejoras visuales aplicadas:
/// - Jerarquía clara: número de habitación → nombre/huésped → estado.
/// - Indicador de grupo como pequeño círculo de color junto al número de
///   habitación (visible de inmediato, sin hacer scroll).
/// - Indicadores (deuda, saldo a favor, OP, sale hoy, vencida, colchón,
///   consumo POS) como chips agrupados en lugar de filas apiladas.
/// - Colores del tema (`appColor`, `colorScheme`) en vez de colores
///   hardcodeados; legible en tema claro y oscuro.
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
    this.seleccionada = false,
    this.onSeleccionToggle,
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

  /// Si la habitación está seleccionada en el modo grupos.
  final bool seleccionada;

  /// Callback para alternar la selección de esta habitación en modo grupos.
  final ValueChanged<int>? onSeleccionToggle;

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

  /// Construye los chips de indicadores operativos (deuda, saldo, OP, etc.).
  List<Widget> _indicadores(BuildContext context, {
    required EstadoVisualHabitacion visual,
    required bool tieneDeuda,
    required bool estadiaVencida,
    required Color colorFavor,
    required Color colorVencida,
    required Color colorDeuda,
    required int? restantes,
  }) {
    final chips = <Widget>[];

    if (widget.reservaPaga) {
      chips.add(_chipEstado(
        context,
        icon: Icons.check_circle,
        label: 'Reserva paga',
        color: colorFavor,
      ));
    }
    if (tieneDeuda) {
      chips.add(_chipEstado(
        context,
        icon: Icons.receipt_long_outlined,
        label: formatoMoneda(widget.deudaPendiente!),
        color: colorDeuda,
      ));
    }
    if (widget.saldoAFavor != null) {
      chips.add(_chipEstado(
        context,
        icon: Icons.account_balance_wallet_outlined,
        label: formatoMoneda(widget.saldoAFavor!),
        color: colorFavor,
      ));
    }
    if (estadiaVencida) {
      chips.add(_chipEstado(
        context,
        icon: Icons.error_outline,
        label: 'Estadía vencida',
        color: colorVencida,
      ));
    } else if (_esDiaDeSalida()) {
      chips.add(_chipEstado(
        context,
        icon: Icons.logout,
        label: 'Sale hoy',
        color: appColor(context, 'info'),
      ));
    }
    if (widget.reserva?.colchonAdicional == true) {
      chips.add(_chipEstado(
        context,
        icon: Icons.bed,
        label: 'Colchón adicional',
        color: appColor(context, 'warning'),
      ));
    }
    if (restantes != null) {
      chips.add(_chipEstado(
        context,
        icon: Icons.timer,
        label: restantes < 0 ? 'OP vencida' : 'OP · $restantes min',
        color: restantes < 0 ? colorVencida : visual.color,
      ));
    }

    return chips.map((w) => Padding(
      padding: const EdgeInsets.only(right: 6, bottom: 4),
      child: w,
    )).toList();
  }

  /// Chip pequeño y redondeado para un indicador operativo.
  Widget _chipEstado(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final esOscuro = Theme.of(context).brightness == Brightness.dark;
    final bg = color.withValues(alpha: esOscuro ? 0.18 : 0.12);
    return Container(
      constraints: const BoxConstraints(minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: color.withValues(alpha: esOscuro ? 0.55 : 0.45),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: esOscuro ? scheme.onSurface : color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Pequeño círculo de color del grupo, usado como indicador visual junto al
  /// número de habitación. Permite distinguir las habitaciones de un grupo sin
  /// mostrar el nombre del grupo (opcional, por tooltip).
  Widget _indicadorGrupo(BuildContext context, {required Color colorGrupo}) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: colorGrupo,
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.9),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
    );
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

    final modoSeleccion = widget.onSeleccionToggle != null;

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
                onTap: modoSeleccion
                    ? () => widget.onSeleccionToggle!(widget.habitacion.id)
                    : widget.onTap,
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
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                      // Número de la habitación con indicador de grupo.
                      // El círculo usa el color del estado operativo; si hay
                      // grupo, se agrega un pequeño círculo de color del grupo
                      // en la esquina superior derecha para distinguirla visualmente.
                      Tooltip(
                        message: hayGrupo
                            ? 'Grupo: $nombreGrupo'
                            : _ocupantesTooltip() ?? '',
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: catColor.withValues(alpha: 0.85),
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
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Text(
                                    widget.habitacion.numero,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                  if (widget.seleccionada)
                                    Container(
                                      width: 14,
                                      height: 14,
                                      decoration: BoxDecoration(
                                        color: scheme.primary,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 2,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.check,
                                        size: 10,
                                        color: Colors.white,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (hayGrupo)
                              Positioned(
                                top: -2,
                                right: -2,
                                child: _indicadorGrupo(
                                  context,
                                  colorGrupo: colorGrupo,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      // Nombre del huésped / capacidad: texto principal.
                      Tooltip(
                        message: _ocupantesTooltip() ?? '',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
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
                            if (hayGrupo)
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: _indicadorGrupo(
                                  context,
                                  colorGrupo: colorGrupo,
                                ),
                              ),
                          ],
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
                      const SizedBox(height: 8),
                      // Chip de estado operativo (Disponible / Ocupada / OP /
                      // Reservada / Aseo / Mantenimiento).
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: catColor.withValues(
                            alpha: esOscuro ? 0.22 : 0.14,
                          ),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: catColor.withValues(
                              alpha: esOscuro ? 0.5 : 0.4,
                            ),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          visual.label.toUpperCase(),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            color: esOscuro
                                ? scheme.onSurface
                                : catColor,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      // Indicadores operativos agrupados en una sola fila.
                      if (_indicadores(
                            context,
                            visual: visual,
                            tieneDeuda: tieneDeuda,
                            estadiaVencida: estadiaVencida,
                            colorFavor: colorFavor,
                            colorVencida: colorVencida,
                            colorDeuda: colorDeuda,
                            restantes: restantes,
                          ).isNotEmpty)
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 6,
                          runSpacing: 4,
                          children: _indicadores(
                            context,
                            visual: visual,
                            tieneDeuda: tieneDeuda,
                            estadiaVencida: estadiaVencida,
                            colorFavor: colorFavor,
                            colorVencida: colorVencida,
                            colorDeuda: colorDeuda,
                            restantes: restantes,
                          ),
                        ),
                    ],
                  ),
                  ),
                ),
              ),
              // Chip de consumo POS (restaurante) en esquina superior derecha.
              if (widget.consumoPos)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Tooltip(
                    message:
                        'El huésped está consumiendo en el restaurante (POS)',
                    child: Container(
                      width: 22,
                      height: 22,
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
                top: 6,
                right: 34,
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
