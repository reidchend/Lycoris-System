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
}
