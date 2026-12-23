/// Interfaz común para el repositorio de ventas del POS.
///
/// Permite usar tanto [PosVentasRepository] (PostgreSQL, producción) como
/// [PosSqliteRepository] (SQLite local, pruebas) de forma intercambiable.
library;

import '../../../core/models/pos_models.dart';

abstract class PosVentaRepositoryBase {
  /// Turnos de caja
  Future<int> abrirTurno({required int usuarioId, double cajaInicial = 0});
  Future<PosSesion?> getTurnoAbierto();
  Future<bool> sesionAbierta();

  // Mesas y habitaciones
  Future<List<PosMesa>> getMesas({bool soloActivos = true});
  Future<List<Habitacion>> getHabitaciones({bool soloActivas = true});

  // Comandas
  Future<int> guardarComanda({
    required int sesionId,
    required List<Map<String, dynamic>> items,
    required double total,
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    String? habitaciones,
  });
  Future<PosComanda?> getComandaAbierta({
    int? mesaId,
    int? habitacionId,
  });
  Future<void> cerrarComanda(int comandaId);
  Future<void> reabrirComanda(int comandaId);
  Future<void> eliminarComanda(int comandaId);
  Future<List<PosComanda>> getComandasAbiertas();

  // Ventas
  Future<int> siguienteCorrelativo();
  Future<int> registrarVenta({
    required int correlativo,
    required double total,
    required List<Map<String, dynamic>> items,
    int? comandaId,
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    int? sesionId,
    double? tasaBs,
  });
  Future<void> aplicarMovimientosVenta({
    required int ventaId,
    required List<Map<String, dynamic>> movimientos,
    String? registradoPor,
  });
}

/// Wrapper que delega a [PosVentasRepository] (PostgreSQL) o a
/// [PosSqliteRepository] (SQLite local) según el backend activo.
///
/// Usa [dynamic] internamente para poder envolver cualquiera de los dos
/// repositorios sin requerir que implementen formalmente esta interfaz.
class PosVentaRepositoryUnified implements PosVentaRepositoryBase {
  PosVentaRepositoryUnified(this._base);

  final dynamic _base;

  @override
  Future<int> abrirTurno({required int usuarioId, double cajaInicial = 0}) =>
      _base.abrirTurno(usuarioId: usuarioId, cajaInicial: cajaInicial);

  @override
  Future<PosSesion?> getTurnoAbierto() => _base.getTurnoAbierto();

  @override
  Future<bool> sesionAbierta() => _base.sesionAbierta();

  @override
  Future<List<PosMesa>> getMesas({bool soloActivos = true}) =>
      _base.getMesas(soloActivos: soloActivos);

  @override
  Future<List<Habitacion>> getHabitaciones({bool soloActivas = true}) =>
      _base.getHabitaciones(soloActivas: soloActivas);

  @override
  Future<int> guardarComanda({
    required int sesionId,
    required List<Map<String, dynamic>> items,
    required double total,
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    String? habitaciones,
  }) =>
      _base.guardarComanda(
        sesionId: sesionId,
        items: items,
        total: total,
        mesaId: mesaId,
        habitacionId: habitacionId,
        usuarioId: usuarioId,
        habitaciones: habitaciones,
      );

  @override
  Future<PosComanda?> getComandaAbierta({
    int? mesaId,
    int? habitacionId,
  }) =>
      _base.getComandaAbierta(mesaId: mesaId, habitacionId: habitacionId);

  @override
  Future<void> cerrarComanda(int comandaId) => _base.cerrarComanda(comandaId);

  @override
  Future<void> reabrirComanda(int comandaId) => _base.reabrirComanda(comandaId);

  @override
  Future<void> eliminarComanda(int comandaId) =>
      _base.eliminarComanda(comandaId);

  @override
  Future<List<PosComanda>> getComandasAbiertas() => _base.getComandasAbiertas();

  @override
  Future<int> siguienteCorrelativo() => _base.siguienteCorrelativo();

  @override
  Future<int> registrarVenta({
    required int correlativo,
    required double total,
    required List<Map<String, dynamic>> items,
    int? comandaId,
    int? mesaId,
    int? habitacionId,
    int? usuarioId,
    int? sesionId,
    double? tasaBs,
  }) =>
      _base.registrarVenta(
        correlativo: correlativo,
        total: total,
        items: items,
        comandaId: comandaId,
        mesaId: mesaId,
        habitacionId: habitacionId,
        usuarioId: usuarioId,
        sesionId: sesionId,
        tasaBs: tasaBs,
      );

  @override
  Future<void> aplicarMovimientosVenta({
    required int ventaId,
    required List<Map<String, dynamic>> movimientos,
    String? registradoPor,
  }) =>
      _base.aplicarMovimientosVenta(
        ventaId: ventaId,
        movimientos: movimientos,
        registradoPor: registradoPor,
      );
}
