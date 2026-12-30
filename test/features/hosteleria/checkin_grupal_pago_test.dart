import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:control_entradas_salidas/core/models/hosteleria_models.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_seed.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hosteleria_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/metodo_pago_models.dart';

/// Tests del flujo de check-in grupal + cobro único del grupo, replicando
/// exactamente lo que hace `CheckinGrupalDialog._finalizar`:
///
/// 1. Check-in de cada habitación con `pago: null` (deuda "Pendiente por
///    cancelar").
/// 2. Lectura de `deudasPendientesGrupo`.
/// 3. `registrarPagoGrupo` con las líneas de cobro del paso 3.
void main() {
  Future<
      ({
        SqliteDbBackend backend,
        HosteleriaRepository repo,
        int habA,
        int habB,
      })> preparar(String prefijo) async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp(prefijo);
    final backend = SqliteDbBackend('${dir.path}/lycoris_checkin_grupal.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await ensureTiposHabitacion(backend);
    await ensureMetodosPago(backend);
    final ahora = DateTime.now().toIso8601String();
    Future<int> crear(String numero) => backend.insert('habitaciones', {
          'numero': numero,
          'piso': 'PB',
          'tipo': 'Matrimonial',
          'tipo_id': 2,
          'activo': 1,
          'estado': 'libre',
          'creado_en': ahora,
        });
    final habA = await crear('01');
    final habB = await crear('02');
    return (
      backend: backend,
      repo: HosteleriaRepository(backend),
      habA: habA,
      habB: habB,
    );
  }

  Future<HostelHuesped> huesped(
    HosteleriaRepository repo,
    String nombre,
    String doc,
  ) =>
      repo.saveHuesped(
        nombre: nombre,
        tipoDocumento: DocumentoTipo.cedula,
        numeroDocumento: doc,
      );

  /// Réplica del pago que construye el diálogo en el paso 3:
  /// `PagoCheckin(metodo: lineas.first.metodo, montoRecibido: total,
  /// cuentaIds: ..., lineas: ...)`.
  PagoCheckin pagoConLineas(List<LineaPago> lineas) => PagoCheckin(
        metodo: lineas.first.metodo,
        montoRecibido: lineas.fold<double>(0, (s, l) => s + l.montoUsd),
        lineas: lineas,
      );

  LineaPago linea(String metodo, double monto) => LineaPago(
        metodo: metodo,
        montoUsd: monto,
        montoOriginal: monto,
        moneda: PagoMoneda.usd,
      );

  test('check-in grupal sin pago + cobro único cubre todas las deudas',
      () async {
    final ctx = await preparar('checkin_grupal_cubre_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Empresa Test');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-11111111');
    final b = await huesped(ctx.repo, 'Luis', 'V-22222222');

    // Paso 1-2 del diálogo: check-in de cada habitación sin pago.
    final r1 = await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );
    final r2 = await ctx.repo.crearEstancia(
      habitacionId: ctx.habB,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: b,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );
    expect(r1.estado, HostelReservaEstado.ocupada);
    expect(r2.estado, HostelReservaEstado.ocupada);

    // Paso 3: deudas reales del grupo y cobro único con una línea.
    final deudas = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    expect(deudas, hasLength(2));
    final totalDeuda =
        deudas.fold<double>(0, (s, d) => s + d.saldoPendiente);
    expect(totalDeuda, closeTo(50, 0.005));

    final resultado = await ctx.repo.cuentas.registrarPagoGrupo(
      pago: pagoConLineas([linea(MetodoPago.efectivo, totalDeuda)]),
      cuentaIds: deudas.map((d) => d.id).toList(),
      grupoId: grupo.id,
      grupoNombre: grupo.nombre,
    );
    expect(resultado.aplicado, closeTo(totalDeuda, 0.005));
    expect(resultado.exceso, closeTo(0, 0.005));
    expect(resultado.pagoIds, isNotEmpty);

    // Las deudas quedan pagadas y el saldo de cada huésped en cero.
    final restantes = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    expect(restantes, isEmpty);
    expect((await ctx.repo.cuentas.resumen(a.id)).saldo, closeTo(0, 0.005));
    expect((await ctx.repo.cuentas.resumen(b.id)).saldo, closeTo(0, 0.005));

    // El pago quedó registrado con referencia de grupo.
    final pagosA = await ctx.repo.cuentas.historialPagos(a.id);
    final pagosB = await ctx.repo.cuentas.historialPagos(b.id);
    expect(pagosA, hasLength(1));
    expect(pagosB, hasLength(1));
    expect(pagosA.single.referencia, startsWith('PAGO-GRUPO'));
    expect(pagosB.single.referencia, startsWith('PAGO-GRUPO'));
  });

  test('cobro grupal con varias líneas de pago aplica el total', () async {
    final ctx = await preparar('checkin_grupal_lineas_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Evento Líneas');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-33333333');
    final b = await huesped(ctx.repo, 'Luis', 'V-44444444');

    await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );
    await ctx.repo.crearEstancia(
      habitacionId: ctx.habB,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: b,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    final deudas = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    final resultado = await ctx.repo.cuentas.registrarPagoGrupo(
      pago: pagoConLineas([
        linea(MetodoPago.efectivo, 30),
        linea(MetodoPago.efectivo, 20),
      ]),
      cuentaIds: deudas.map((d) => d.id).toList(),
      grupoId: grupo.id,
      grupoNombre: grupo.nombre,
    );
    expect(resultado.aplicado, closeTo(50, 0.005));
    expect(
        await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id), isEmpty);
  });

  test('la deuda previa trasladada queda pendiente si el pago no la cubre',
      () async {
    // Reproduce el bug reportado: el huésped trae una deuda de una estancia
    // anterior; el check-in la traslada a la nueva estancia del grupo y el
    // cobro calculado solo con el costo de la habitación la deja pendiente.
    final ctx = await preparar('checkin_grupal_traslada_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Congreso');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-55555555');

    // Estancia anterior sin pagar (fuera del grupo).
    await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora.subtract(const Duration(days: 2)),
      fechaSalida: ahora.subtract(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
    );
    final deudaPrevia = await ctx.repo.cuentas.deudaPendientePorReserva();
    expect(deudaPrevia.values.fold<double>(0, (s, v) => s + v),
        closeTo(25, 0.005));

    // Check-in grupal de Ana en la habitación B (con grupo).
    await ctx.repo.crearEstancia(
      habitacionId: ctx.habB,
      fechaIngreso: ahora,
      fechaSalida: ahora.add(const Duration(days: 1)),
      titular: a,
      capacidadMax: 2,
      ocupar: true,
      grupoId: grupo.id,
    );

    // El check-in traslada la deuda previa: el grupo debe 50 (25 habitación +
    // 25 traslado), no solo los 25 de la habitación.
    final deudas = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    final total = deudas.fold<double>(0, (s, d) => s + d.saldoPendiente);
    expect(total, closeTo(50, 0.005));

    // Cobro hecho solo con el estimado de la habitación (25): la diferencia
    // queda pendiente. Esto es lo que ve el usuario como "cuenta pendiente".
    final resultado = await ctx.repo.cuentas.registrarPagoGrupo(
      pago: pagoConLineas([linea(MetodoPago.efectivo, 25)]),
      cuentaIds: deudas.map((d) => d.id).toList(),
      grupoId: grupo.id,
      grupoNombre: grupo.nombre,
    );
    expect(resultado.aplicado, closeTo(25, 0.005));

    final restantes = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    expect(restantes, isNotEmpty);
    expect(
        restantes.fold<double>(0, (s, d) => s + d.saldoPendiente),
        closeTo(25, 0.005));
  });

  test('registrarPagoGrupo sin deudas pendientes lanza error', () async {
    final ctx = await preparar('checkin_grupal_vacias_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Sin Deudas');
    await expectLater(
      ctx.repo.cuentas.registrarPagoGrupo(
        pago: pagoConLineas([linea(MetodoPago.efectivo, 25)]),
        cuentaIds: const [],
        grupoId: grupo.id,
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('check-in desde reserva existente + cobro grupal funciona', () async {
    // Flujo con reserva previa: realizarCheckInCompleto en vez de
    // crearEstancia, y luego el cobro único del grupo.
    final ctx = await preparar('checkin_grupal_desde_reserva_');
    final grupo = await ctx.repo.crearGrupo(nombre: 'Reserva Previa');
    final ahora = DateTime.now();
    final a = await huesped(ctx.repo, 'Ana', 'V-66666666');

    // Reserva futura (sin ocupar) con grupo asignado.
    final reserva = await ctx.repo.crearEstancia(
      habitacionId: ctx.habA,
      fechaIngreso: ahora.add(const Duration(days: 1)),
      fechaSalida: ahora.add(const Duration(days: 2)),
      titular: a,
      capacidadMax: 2,
      ocupar: false,
      grupoId: grupo.id,
    );
    expect(reserva.estado, HostelReservaEstado.reservada);

    // Check-in desde la reserva existente.
    final ocupada = await ctx.repo.realizarCheckInCompleto(
      reservaId: reserva.id,
      titular: a,
      capacidadMax: 2,
      grupoId: grupo.id,
    );
    expect(ocupada.estado, HostelReservaEstado.ocupada);

    final deudas = await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id);
    expect(deudas, isNotEmpty);
    final resultado = await ctx.repo.cuentas.registrarPagoGrupo(
      pago: pagoConLineas([
        linea(
          MetodoPago.efectivo,
          deudas.fold<double>(0, (s, d) => s + d.saldoPendiente),
        ),
      ]),
      cuentaIds: deudas.map((d) => d.id).toList(),
      grupoId: grupo.id,
      grupoNombre: grupo.nombre,
    );
    expect(resultado.aplicado, greaterThan(0));
    expect(
        await ctx.repo.cuentas.deudasPendientesGrupo(grupo.id), isEmpty);
  });
}
