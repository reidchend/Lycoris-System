import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/hostel_conexion.dart';
import '../../data/hostel_conexion_estado.dart';

class HostelConexionBanner extends ConsumerWidget {
  const HostelConexionBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conexion = ref.watch(hostelConexionProvider);
    final scheme = Theme.of(context).colorScheme;

    if (conexion.estado == HostelEstadoConexion.conectado) {
      return const SizedBox.shrink();
    }

    if (conexion.estado == HostelEstadoConexion.conectando) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(
            color: scheme.primary,
            backgroundColor: scheme.primary.withValues(alpha: 0.15),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Icon(Icons.sync, size: 16, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    conexion.pendienteReintento
                        ? (conexion.mensaje ?? 'Reintentando conexión…')
                        : 'Conectando con el servidor…',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final color = conexion.estado == HostelEstadoConexion.servidorLento
        ? appColor(context, 'warning')
        : scheme.error;
    final icono = switch (conexion.estado) {
      HostelEstadoConexion.sinRed => Icons.wifi_off,
      HostelEstadoConexion.servidorLento => Icons.slow_motion_video,
      HostelEstadoConexion.sinConfigurar => Icons.settings,
      _ => Icons.cloud_off,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Icon(icono, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  conexion.mensaje ??
                      'No se pudo conectar con el servidor.',
                  style: TextStyle(fontSize: 12, color: scheme.onSurface),
                ),
              ),
              TextButton.icon(
                onPressed: () =>
                    ref.read(hostelConexionProvider.notifier).reintentar(),
                icon: Icon(Icons.refresh, size: 18, color: scheme.primary),
                label: Text(
                  'Reintentar',
                  style: TextStyle(color: scheme.primary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
