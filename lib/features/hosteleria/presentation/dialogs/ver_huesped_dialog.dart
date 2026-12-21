import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../data/hosteleria_repository.dart';
import '../widgets/dialog_cerrar_x.dart';
import 'editar_huesped_dialog.dart';

/// Muestra los datos del huésped en modo solo lectura con un botón para editar.
Future<bool?> showVerHuespedDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required HostelHuesped huesped,
}) async {
  return showDialog<bool?>(
    context: context,
    builder: (_) => _VerHuespedDialog(
      repo: repo,
      huesped: huesped,
    ),
  );
}

class _VerHuespedDialog extends StatelessWidget {
  const _VerHuespedDialog({
    required this.repo,
    required this.huesped,
  });

  final HosteleriaRepository repo;
  final HostelHuesped huesped;

  @override
  Widget build(BuildContext context) {
    final documento = huesped.documento ?? '';
    final nombreCompleto = huesped.nombreCompleto.isNotEmpty
        ? huesped.nombreCompleto
        : 'Sin nombre';
    final fechaNacimiento = huesped.fechaNacimiento != null
        ? DateFormat('dd/MM/yyyy').format(huesped.fechaNacimiento!)
        : '—';

    return DialogoConCerrarX(
      onCerrar: () => Navigator.pop(context, false),
      child: AlertDialog(
        title: Text('Datos de $nombreCompleto'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DatoRow(
                  label: 'Nombre completo',
                  valor: nombreCompleto,
                  icono: Icons.person_outlined,
                ),
                const SizedBox(height: 10),
                if (documento.isNotEmpty) ...[
                  _DatoRow(
                    label: 'Documento',
                    valor: documento,
                    icono: Icons.badge_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                if (huesped.tipoDocumento != null) ...[
                  _DatoRow(
                    label: 'Tipo de documento',
                    valor: huesped.tipoDocumento!,
                    icono: Icons.credit_card_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                _DatoRow(
                  label: 'Fecha de nacimiento',
                  valor: fechaNacimiento,
                  icono: Icons.cake_outlined,
                ),
                const SizedBox(height: 10),
                if (huesped.estadoCivil != null && huesped.estadoCivil!.isNotEmpty) ...[
                  _DatoRow(
                    label: 'Estado civil',
                    valor: huesped.estadoCivil!,
                    icono: Icons.favorite_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                if (huesped.nacionalidad != null &&
                    huesped.nacionalidad!.isNotEmpty) ...[
                  _DatoRow(
                    label: 'Nacionalidad',
                    valor: huesped.nacionalidad!,
                    icono: Icons.flag_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                if (huesped.profesion != null &&
                    huesped.profesion!.isNotEmpty) ...[
                  _DatoRow(
                    label: 'Profesión',
                    valor: huesped.profesion!,
                    icono: Icons.work_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                if (huesped.procedencia != null &&
                    huesped.procedencia!.isNotEmpty) ...[
                  _DatoRow(
                    label: 'Procedencia',
                    valor: huesped.procedencia!,
                    icono: Icons.location_on_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                if (huesped.destino != null && huesped.destino!.isNotEmpty) ...[
                  _DatoRow(
                    label: 'Destino',
                    valor: huesped.destino!,
                    icono: Icons.directions_car_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                if (huesped.telefono != null &&
                    huesped.telefono!.isNotEmpty) ...[
                  _DatoRow(
                    label: 'Teléfono',
                    valor: huesped.telefono!,
                    icono: Icons.phone_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                if (huesped.correo != null && huesped.correo!.isNotEmpty) ...[
                  _DatoRow(
                    label: 'Correo electrónico',
                    valor: huesped.correo!,
                    icono: Icons.email_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                if (huesped.notas != null && huesped.notas!.isNotEmpty) ...[
                  _DatoRow(
                    label: 'Notas',
                    valor: huesped.notas!,
                    icono: Icons.note_outlined,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cerrar'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(context, true);
              final editado = await showEditarHuespedDialog(
                context,
                repo: repo,
                huesped: huesped,
                titulo: 'Editar ficha de registro',
              );
              if (editado == true && context.mounted) {
                Navigator.pop(context, true);
              }
            },
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Editar datos'),
          ),
        ],
      ),
    );
  }
}

class _DatoRow extends StatelessWidget {
  const _DatoRow({
    required this.label,
    required this.valor,
    required this.icono,
  });

  final String label;
  final String valor;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icono, size: 18, color: scheme.onSurfaceVariant),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                valor,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
