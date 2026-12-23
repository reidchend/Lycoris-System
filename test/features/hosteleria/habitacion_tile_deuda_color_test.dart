import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/habitacion_models.dart';
import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/core/theme/app_theme.dart';
import 'package:control_entradas_salidas/core/utils/formato_moneda.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/widgets/habitacion_tile.dart';

void main() {
  const habitacion = Habitacion(
    id: 1,
    numero: '03',
    piso: 'PB',
    tipo: 'Matrimonial',
    capacidad: 2,
    estado: EstadoHabitacion.libre,
  );

  HostelReserva reserva({
    required HostelReservaEstado estado,
  }) {
    final ahora = DateTime.now();
    return HostelReserva(
      id: 7,
      habitacionId: habitacion.id,
      huespedId: 5,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      estado: estado,
      huespedNombre: 'Ana Pérez',
      personasAlojadas: 1,
    );
  }

  Future<Color> bordeInferior(
    WidgetTester tester, {
    required HostelReservaEstado estado,
    double? deuda,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(mode: ThemeMode.light).theme,
        home: Scaffold(
          body: HabitacionTile(
            habitacion: habitacion,
            reserva: reserva(estado: estado),
            deudaPendiente: deuda,
            onTap: () {},
            onCambiarEstado: (_) {},
            onVerCuentas: () {},
          ),
        ),
      ),
    );

    final contenedor = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(HabitacionTile),
            matching: find.byType(Container),
          )
          .first,
    );
    final border = (contenedor.decoration as BoxDecoration).border as Border;
    return border.bottom.color;
  }

  testWidgets('la deuda pendiente usa el borde inferior del color de deuda',
      (tester) async {
    final conDeuda = await bordeInferior(
      tester,
      estado: HostelReservaEstado.ocupada,
      deuda: 1234.56,
    );
    final context = tester.element(find.byType(HabitacionTile));
    final scheme = Theme.of(context).colorScheme;

    // El borde inferior usa el color de deuda (amarillo), no el naranja de reservada.
    expect(conDeuda, appColor(context, 'deuda').withValues(alpha: 0.90));

    // El número de habitación se muestra en el avatar.
    expect(find.text('03'), findsOneWidget);

    // El monto de la deuda se resalta en rojo.
    expect(
      find.textContaining(formatoMoneda(1234.56)),
      findsOneWidget,
    );
  });

  testWidgets('una reservada sin deuda no usa el color de deuda',
      (tester) async {
    final conDeuda = await bordeInferior(
      tester,
      estado: HostelReservaEstado.ocupada,
      deuda: 1234.56,
    );
    final reservada = await bordeInferior(
      tester,
      estado: HostelReservaEstado.reservada,
    );

    expect(reservada, isNot(conDeuda));
    // La reservada conserva su naranja (warning) en el borde inferior.
    final context = tester.element(find.byType(HabitacionTile));
    expect(reservada, appColor(context, 'warning').withValues(alpha: 0.90));
  });
}
