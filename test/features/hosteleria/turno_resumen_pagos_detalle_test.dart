import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/core/models/usuario.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_reporte_providers.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_session.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_turnos_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_providers.dart';
import 'package:control_entradas_salidas/features/hosteleria/presentation/screens/hostel_turno_resumen_screen.dart';

class _SesionFija extends HostelSessionNotifier {
  @override
  HostelSesionActiva? build() => const HostelSesionActiva(
        usuario: Usuario(id: 1, nombre: 'Ana'),
        sesionId: 7,
      );
}

void main() {
  testWidgets(
      'El resumen del turno muestra una sola lista con boton de detalle por venta',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final reserva = ReservaTurnoResumen(
      reservaId: 11,
      fechaInicio: DateTime(2026, 12, 22),
      fechaFin: DateTime(2026, 12, 22),
      estado: 'ocupada',
      modalidad: 'noche',
      habitacionNumero: '101',
      habitacionTipo: 'Doble',
      huespedNombre: 'Juan Pérez',
      totalCobradoTurno: 50,
      cobrosTurno: 2,
      saldoPendiente: 0,
    );
    final List<PagoTurnoResumen> pagos = [
      PagoTurnoResumen(
        id: 1,
        creadoEn: DateTime(2026, 12, 22, 10, 15),
        metodo: 'efectivo_usd',
        monto: 30,
        montoEfectivo: 30,
        montoFavor: 0,
        moneda: 'USD',
        referencia: null,
        reservaId: 11,
        huespedNombre: 'Juan Pérez',
      ),
      PagoTurnoResumen(
        id: 2,
        creadoEn: DateTime(2026, 12, 22, 11, 20),
        metodo: 'pago_movil_bs',
        monto: 20,
        montoEfectivo: 20,
        montoFavor: 0,
        moneda: 'BS',
        referencia: 'REF-987',
        reservaId: 11,
        huespedNombre: 'Juan Pérez',
      ),
    ];
    final backend = SqliteDbBackend('no_usado.db');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostelSessionProvider.overrideWith(_SesionFija.new),
          hostelTurnosRepoProvider
              .overrideWithValue(HostelTurnosRepository(backend)),
          hostelReporteRepoProvider
              .overrideWithValue(HostelReporteRepository(backend)),
          hostelSesionPorIdProvider(7).overrideWith((ref) async => null),
          hostelReservasTurnoProvider
              .overrideWith((ref, args) async => [reserva]),
          hostelPagosTurnoProvider.overrideWith((ref, args) async => pagos),
        ],
        child: const MaterialApp(home: HostelTurnoResumenScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Habitaciones vendidas / ocupadas en mi turno'),
        findsOneWidget);
    expect(find.text('Pagos del turno'), findsNothing);
    expect(find.text('101'), findsOneWidget);
    expect(find.text('Ver (2)'), findsOneWidget);

    final tablaHorizontal = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
    );
    await tester.drag(tablaHorizontal, const Offset(-700, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver (2)'));
    await tester.pumpAndSettle();

    expect(find.text('Pagos · Hab. 101'), findsOneWidget);
    expect(find.text('Detalle de cobros'), findsOneWidget);
    expect(find.text('REF-987'), findsOneWidget);
    expect(find.text('2 pago(s) · Total: \$50'), findsOneWidget);

    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Pagos · Hab. 101'), findsNothing);
  });
}
