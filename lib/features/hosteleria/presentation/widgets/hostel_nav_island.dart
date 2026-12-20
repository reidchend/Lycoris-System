import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/hostel_timeline_providers.dart';

const Color _azulMac = Color(0xFF0A84FF);

/// Isla de navegación central con estilo macOS (Dynamic Island).
///
/// Colapsada muestra la sección activa (y la vista si corresponde). Al tocarla
/// se expande para mostrar los botones de secciones y vistas; se cierra con el
/// chevrón, al elegir una opción o al tocar fuera (lo maneja el padre).
class HostelNavIsland extends StatelessWidget {
  const HostelNavIsland({
    super.key,
    required this.abierto,
    required this.onToggle,
    required this.seccion,
    required this.onSeccionChanged,
    required this.vista,
    required this.onVistaChanged,
  });

  final bool abierto;
  final VoidCallback onToggle;
  final int seccion;
  final ValueChanged<int> onSeccionChanged;
  final HostelVista vista;
  final ValueChanged<HostelVista> onVistaChanged;

  ({IconData icon, String label}) get _seccionActual => switch (seccion) {
        0 => (icon: Icons.grid_view_rounded, label: 'Habitaciones'),
        1 => (icon: Icons.receipt_long_rounded, label: 'Cuentas'),
        _ => (icon: Icons.groups_2_rounded, label: 'Grupos'),
      };

  String get _resumenCerrado {
    final base = _seccionActual.label;
    if (seccion == 0 && vista != HostelVista.actual) {
      final vistaLabel = vista == HostelVista.semana ? 'Semana' : 'Mes';
      return '$base · $vistaLabel';
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final disponible = constraints.maxWidth.isFinite
            ? math.max(0.0, constraints.maxWidth - 24)
            : 500.0;
        final anchoAbierto = math.min(500.0, disponible);
        final anchoCerrado = math.min(252.0, disponible);

        return Container(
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
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: abierto
                ? SizedBox(
                    key: const Key('hostel_nav_island_abierta'),
                    width: anchoAbierto,
                    child: _PanelAbierto(
                      seccion: seccion,
                      vista: vista,
                      onSeccionChanged: onSeccionChanged,
                      onVistaChanged: onVistaChanged,
                      onToggle: onToggle,
                    ),
                  )
                : SizedBox(
                    key: const Key('hostel_nav_island_colapsada'),
                    width: anchoCerrado,
                    child: _PildoraCerrada(
                      icono: _seccionActual.icon,
                      etiqueta: _resumenCerrado,
                      onTap: onToggle,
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
/// una barrera que la cierra al tocar fuera.
class HostelNavIslandOverlay extends StatelessWidget {
  const HostelNavIslandOverlay({
    super.key,
    required this.abierto,
    required this.top,
    required this.seccion,
    required this.vista,
    required this.onToggle,
    required this.onClose,
    required this.onSeccionChanged,
    required this.onVistaChanged,
  });

  final bool abierto;
  final double top;
  final int seccion;
  final HostelVista vista;
  final VoidCallback onToggle;
  final VoidCallback onClose;
  final ValueChanged<int> onSeccionChanged;
  final ValueChanged<HostelVista> onVistaChanged;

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
                vista: vista,
                onVistaChanged: onVistaChanged,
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
    required this.vista,
    required this.onSeccionChanged,
    required this.onVistaChanged,
    required this.onToggle,
  });

  final int seccion;
  final HostelVista vista;
  final ValueChanged<int> onSeccionChanged;
  final ValueChanged<HostelVista> onVistaChanged;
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
          if (seccion == 0) ...[
            const SizedBox(height: 9),
            Divider(
              height: 1,
              thickness: 1,
              color: Colors.white.withValues(alpha: 0.10),
            ),
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Text(
                    'Vista',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.5),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                _BotonIsla(
                  key: const Key('hostel_nav_island_vista_actual'),
                  icono: Icons.grid_view_outlined,
                  etiqueta: 'Actual',
                  seleccionado: vista == HostelVista.actual,
                  onTap: () => onVistaChanged(HostelVista.actual),
                ),
                _BotonIsla(
                  key: const Key('hostel_nav_island_vista_semana'),
                  icono: Icons.view_week_outlined,
                  etiqueta: 'Semana',
                  seleccionado: vista == HostelVista.semana,
                  onTap: () => onVistaChanged(HostelVista.semana),
                ),
                _BotonIsla(
                  key: const Key('hostel_nav_island_vista_mes'),
                  icono: Icons.calendar_month_outlined,
                  etiqueta: 'Mes',
                  seleccionado: vista == HostelVista.mes,
                  onTap: () => onVistaChanged(HostelVista.mes),
                ),
              ],
            ),
          ],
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
