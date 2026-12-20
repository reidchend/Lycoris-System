import 'dart:math' as math;

import 'package:flutter/material.dart';

const Color _azulMac = Color(0xFF0A84FF);

/// Isla de navegación central con estilo macOS (Dynamic Island).
///
/// Colapsada muestra la sección activa. Se expande al pasar el ratón por encima
/// o al tocarla, y muestra los botones de secciones; se cierra con el chevrón,
/// al elegir una sección, al salir con el ratón o al tocar fuera (lo maneja el
/// padre).
class HostelNavIsland extends StatelessWidget {
  const HostelNavIsland({
    super.key,
    required this.abierto,
    required this.onToggle,
    required this.seccion,
    required this.onSeccionChanged,
    this.onHoverEnter,
    this.onHoverExit,
  });

  final bool abierto;
  final VoidCallback onToggle;
  final int seccion;
  final ValueChanged<int> onSeccionChanged;
  final VoidCallback? onHoverEnter;
  final VoidCallback? onHoverExit;

  ({IconData icon, String label}) get _seccionActual => switch (seccion) {
        0 => (icon: Icons.grid_view_rounded, label: 'Habitaciones'),
        1 => (icon: Icons.receipt_long_rounded, label: 'Cuentas'),
        _ => (icon: Icons.groups_2_rounded, label: 'Grupos'),
      };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final disponible = constraints.maxWidth.isFinite
            ? math.max(0.0, constraints.maxWidth - 24)
            : 400.0;
        final anchoAbierto = math.min(400.0, disponible);
        final anchoCerrado = math.min(236.0, disponible);

        return MouseRegion(
          onEnter: (_) => onHoverEnter?.call(),
          onExit: (_) => onHoverExit?.call(),
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xF20D0E12), Color(0xF21B1C22)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.38),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: abierto
                  ? SizedBox(
                      key: const Key('hostel_nav_island_abierta'),
                      width: anchoAbierto,
                      child: _PanelAbierto(
                        seccion: seccion,
                        onSeccionChanged: onSeccionChanged,
                        onToggle: onToggle,
                      ),
                    )
                  : SizedBox(
                      key: const Key('hostel_nav_island_colapsada'),
                      width: anchoCerrado,
                      child: _PildoraCerrada(
                        icono: _seccionActual.icon,
                        etiqueta: _seccionActual.label,
                        onTap: onToggle,
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// Capa flotante lista para añadir como hija de un [Stack]: coloca la isla
/// centrada en la parte superior y, cuando está abierta, bloquea el fondo con
/// una barrera que la cierra al tocar fuera. El hover se delega al padre.
class HostelNavIslandOverlay extends StatelessWidget {
  const HostelNavIslandOverlay({
    super.key,
    required this.abierto,
    required this.top,
    required this.seccion,
    required this.onToggle,
    required this.onClose,
    required this.onSeccionChanged,
    this.onHoverEnter,
    this.onHoverExit,
  });

  final bool abierto;
  final double top;
  final int seccion;
  final VoidCallback onToggle;
  final VoidCallback onClose;
  final ValueChanged<int> onSeccionChanged;
  final VoidCallback? onHoverEnter;
  final VoidCallback? onHoverExit;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Stack(
        children: [
          if (abierto)
            GestureDetector(
              key: const Key('hostel_nav_island_barrera'),
              behavior: HitTestBehavior.opaque,
              onTap: onClose,
            ),
          Positioned(
            top: top,
            left: 0,
            right: 0,
            child: Center(
              child: HostelNavIsland(
                abierto: abierto,
                onToggle: onToggle,
                seccion: seccion,
                onSeccionChanged: onSeccionChanged,
                onHoverEnter: onHoverEnter,
                onHoverExit: onHoverExit,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PildoraCerrada extends StatelessWidget {
  const _PildoraCerrada({
    required this.icono,
    required this.etiqueta,
    required this.onTap,
  });

  final IconData icono;
  final String etiqueta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('hostel_nav_island_toggle'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Icon(icono, size: 18, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  etiqueta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PanelAbierto extends StatelessWidget {
  const _PanelAbierto({
    required this.seccion,
    required this.onSeccionChanged,
    required this.onToggle,
  });

  final int seccion;
  final ValueChanged<int> onSeccionChanged;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: Color(0xFF32D74B),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Navegación',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.62),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              Tooltip(
                message: 'Cerrar navegación',
                child: InkWell(
                  key: const Key('hostel_nav_island_cerrar'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: onToggle,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.keyboard_arrow_up_rounded,
                      size: 18,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _BotonIsla(
                key: const Key('hostel_nav_island_seccion_0'),
                icono: Icons.grid_view_rounded,
                etiqueta: 'Habitaciones',
                seleccionado: seccion == 0,
                onTap: () => onSeccionChanged(0),
              ),
              _BotonIsla(
                key: const Key('hostel_nav_island_seccion_1'),
                icono: Icons.receipt_long_rounded,
                etiqueta: 'Cuentas',
                seleccionado: seccion == 1,
                onTap: () => onSeccionChanged(1),
              ),
              _BotonIsla(
                key: const Key('hostel_nav_island_seccion_2'),
                icono: Icons.groups_2_rounded,
                etiqueta: 'Grupos',
                seleccionado: seccion == 2,
                onTap: () => onSeccionChanged(2),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BotonIsla extends StatelessWidget {
  const _BotonIsla({
    super.key,
    required this.icono,
    required this.etiqueta,
    required this.seleccionado,
    required this.onTap,
  });

  final IconData icono;
  final String etiqueta;
  final bool seleccionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorTexto =
        seleccionado ? Colors.white : Colors.white.withValues(alpha: 0.76);
    return Material(
      color: seleccionado ? _azulMac : Colors.white.withValues(alpha: 0.06),
      shape: StadiumBorder(
        side: BorderSide(
          color: seleccionado ? _azulMac : Colors.white.withValues(alpha: 0.10),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: 16, color: colorTexto),
              const SizedBox(width: 5),
              Text(
                etiqueta,
                style: TextStyle(
                  color: colorTexto,
                  fontSize: 12.5,
                  fontWeight: seleccionado ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
