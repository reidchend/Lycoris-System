import 'package:flutter/material.dart';

/// Título de sección con icono y acción opcional para la pantalla de reportes.
class SeccionTituloReporte extends StatelessWidget {
  const SeccionTituloReporte({
    super.key,
    required this.titulo,
    required this.icono,
    this.accion,
  });

  final String titulo;
  final IconData icono;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icono, size: 20, color: scheme.primary),
        const SizedBox(width: 8),
        Text(
          titulo,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        const Spacer(),
        if (accion != null) accion!,
      ],
    );
  }
}

/// Skeleton para tarjetas KPI mientras cargan.
class KpiSkeleton extends StatelessWidget {
  const KpiSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 14,
                width: 80,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 28,
                width: 120,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ),
      );
}

/// Skeleton para gráficos mientras cargan.
class ChartSkeleton extends StatelessWidget {
  const ChartSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Card(
        child: Container(
          height: 220,
          alignment: Alignment.center,
          child: const CircularProgressIndicator(),
        ),
      );
}

/// Skeleton para listas mientras cargan.
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Card(
        child: Column(
          children: List.generate(3, (i) => Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 14,
                            width: 120,
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            height: 12,
                            width: 80,
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )),
        ),
      );
}

/// Placeholder de error para gráficos.
class ErrorChart extends StatelessWidget {
  const ErrorChart(this.msg, {super.key});
  final String msg;

  @override
  Widget build(BuildContext context) => Card(
        child: Container(
          height: 220,
          alignment: Alignment.center,
          child: SelectableText(msg, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
      );
}
