import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:control_entradas_salidas/features/hosteleria/data/hostel_reporte_repository.dart';
import 'package:control_entradas_salidas/features/hosteleria/data/hostel_sqlite_backend.dart';

void main() {
  test('huespedesDiarios carga acompañantes y vehículos sin placeholders inválidos',
      () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_reporte_diario_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_reporte.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final tipoId = await backend.insert('tipos_habitacion', {
      'nombre': 'Doble',
      'capacidad': 2,
      'activo': 1,
    });
    final habId = await backend.insert('habitaciones', {
      'numero': '101',
      'tipo_id': tipoId,
      'activo': 1,
    });
    final titularId = await backend.insert('hosteleria_huespedes', {
      'nombre': 'Ana',
      'apellido': 'Pérez',
    });
    final acompId = await backend.insert('hosteleria_huespedes', {
      'nombre': 'Luis',
      'apellido': 'Gómez',
    });

    final hoy = DateTime.now();
    final fecha = '${hoy.year}-${hoy.month.toString().padLeft(2, '0')}-'
        '${hoy.day.toString().padLeft(2, '0')}';
    final reservaId = await backend.insert('hosteleria_reservas', {
      'habitacion_id': habId,
      'huesped_id': titularId,
      'fecha_inicio': fecha,
      'fecha_fin': fecha,
      'estado': 'ocupada',
      'modalidad': 'noche',
    });
    await backend.insert('hosteleria_reserva_personas', {
      'reserva_id': reservaId,
      'huesped_id': acompId,
      'rol': 'acompanante',
    });
    await backend.insert('hosteleria_vehiculos', {
      'reserva_id': reservaId,
      'placa': 'ABC-123',
      'modelo': 'Sedán',
    });

    final repo = HostelReporteRepository(backend);
    final filas = await repo.huespedesDiarios(desde: hoy, hasta: hoy);

    expect(filas, hasLength(1));
    expect(filas.single.huespedNombre, 'Ana');
    expect(filas.single.acompanantes, hasLength(1));
    expect(filas.single.acompanantes.single.nombre, 'Luis');
    expect(filas.single.vehiculos, hasLength(1));
    expect(filas.single.vehiculos.single.placa, 'ABC-123');
  });

  test('pagosDelTurno consulta columnas existentes y deriva la moneda del catálogo',
      () async {
    SqliteDbBackend.initFFI();
    final dir = await Directory.systemTemp.createTemp('hostel_pagos_turno_');
    final backend = SqliteDbBackend('${dir.path}/lycoris_pagos.db');
    await backend.open();
    addTearDown(() async {
      await backend.db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final tipoId = await backend.insert('tipos_habitacion', {
      'nombre': 'Doble',
      'capacidad': 2,
      'activo': 1,
    });
    final habId = await backend.insert('habitaciones', {
      'numero': '102',
      'tipo_id': tipoId,
      'activo': 1,
    });
    final huespedId = await backend.insert('hosteleria_huespedes', {
      'nombre': 'Ana',
    });
    final reservaId = await backend.insert('hosteleria_reservas', {
      'habitacion_id': habId,
      'huesped_id': huespedId,
      'fecha_inicio': '2026-12-22',
      'fecha_fin': '2026-12-22',
      'estado': 'ocupada',
      'modalidad': 'noche',
    });
    await backend.insert('hosteleria_pagos', {
      'huesped_id': huespedId,
      'reserva_id': reservaId,
      'sesion_id': 7,
      'metodo': 'pago_movil_bs',
      'monto': 25,
      'monto_efectivo': 25,
      'monto_favor': 0,
      'referencia': 'REF-123',
      'creado_en': DateTime.now().toIso8601String(),
    });

    final repo = HostelReporteRepository(backend);
    final pagos = await repo.pagosDelTurno(
      sesionId: 7,
      desde: DateTime.now().subtract(const Duration(hours: 12)),
      hasta: DateTime.now().add(const Duration(hours: 1)),
    );

    expect(pagos, hasLength(1));
    expect(pagos.single.metodo, 'pago_movil_bs');
    expect(pagos.single.moneda, 'BS');
    expect(pagos.single.referencia, 'REF-123');
    expect(pagos.single.habitacionNumero, '102');
    expect(pagos.single.huespedNombre, 'Ana');
  });
}
