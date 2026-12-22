import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'hostel_db_notifier.dart';
import 'hostel_reporte_repository.dart';
import 'hostel_turno_models.dart';

export 'hostel_reporte_repository.dart';

/// Turnos de hostelería (para acceso al repositorio de turnos desde providers
/// de reportes).
import 'hosteleria_providers.dart' show hostelTurnosRepoProvider;

/// Repositorio de reportes compartido.
final hostelReporteRepoProvider = Provider<HostelReporteRepository?>((ref) {
  final backend = ref.watch(hostelDbBackendProvider);
  if (backend == null) return null;
  return HostelReporteRepository(backend);
});

/// Rango de fechas para los reportes (por defecto mes actual).
class ReporteRango {
  const ReporteRango({required this.desde, required this.hasta});

  final DateTime desde;
  final DateTime hasta;

  static ReporteRango mesActual() {
    final ahora = DateTime.now();
    final desde = DateTime(ahora.year, ahora.month, 1);
    final hasta = DateTime(ahora.year, ahora.month + 1, 0);
    return ReporteRango(desde: desde, hasta: hasta);
  }

  static ReporteRango semanaActual() {
    final ahora = DateTime.now();
    final desde = ahora.subtract(Duration(days: ahora.weekday - 1));
    final hasta = desde.add(const Duration(days: 6));
    return ReporteRango(
        desde: DateTime(desde.year, desde.month, desde.day),
        hasta: DateTime(hasta.year, hasta.month, hasta.day));
  }

  static ReporteRango anoActual() {
    final ahora = DateTime.now();
    return ReporteRango(
        desde: DateTime(ahora.year, 1, 1),
        hasta: DateTime(ahora.year, 12, 31));
  }
}

/// Provider del rango seleccionado (estado local de la pantalla de reportes).
final hostelReporteRangoProvider =
    StateProvider<ReporteRango>((ref) => ReporteRango.mesActual());

/// KPIs del periodo.
final hostelKpisProvider = FutureProvider.autoDispose<KpisPeriodo>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  final rango = ref.watch(hostelReporteRangoProvider);
  if (repo == null) {
    return KpisPeriodo(
      desde: rango.desde,
      hasta: rango.hasta,
      totalHabitaciones: 0,
      diasPeriodo: 0,
      ocupacionPromedio: 0,
      totalEstancias: 0,
      ingresosTotales: 0,
      adr: 0,
      revpar: 0,
      ticketPromedio: 0,
    );
  }
  return repo.kpisPeriodo(desde: rango.desde, hasta: rango.hasta);
});

/// Ocupación por día.
final hostelOcupacionDiaProvider =
    FutureProvider.autoDispose<List<OcupacionDia>>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  final rango = ref.watch(hostelReporteRangoProvider);
  if (repo == null) return const [];
  return repo.ocupacionPorDia(desde: rango.desde, hasta: rango.hasta);
});

/// Ocupación por semana.
final hostelOcupacionSemanaProvider =
    FutureProvider.autoDispose<List<OcupacionSemana>>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  final rango = ref.watch(hostelReporteRangoProvider);
  if (repo == null) return const [];
  return repo.ocupacionPorSemana(desde: rango.desde, hasta: rango.hasta);
});

/// Ocupación por mes.
final hostelOcupacionMesProvider =
    FutureProvider.autoDispose<List<OcupacionMes>>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  final rango = ref.watch(hostelReporteRangoProvider);
  if (repo == null) return const [];
  return repo.ocupacionPorMes(desde: rango.desde, hasta: rango.hasta);
});

/// Ingresos por tipo de habitación.
final hostelIngresosPorTipoProvider =
    FutureProvider.autoDispose<List<IngresoPorTipo>>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  final rango = ref.watch(hostelReporteRangoProvider);
  if (repo == null) return const [];
  return repo.ingresosPorTipo(desde: rango.desde, hasta: rango.hasta);
});

/// Ingresos por modalidad.
final hostelIngresosPorModalidadProvider =
    FutureProvider.autoDispose<List<IngresoPorModalidad>>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  final rango = ref.watch(hostelReporteRangoProvider);
  if (repo == null) return const [];
  return repo.ingresosPorModalidad(desde: rango.desde, hasta: rango.hasta);
});

/// Ingresos por día (para gráfico).
final hostelIngresosPorDiaProvider =
    FutureProvider.autoDispose<List<IngresoDia>>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  final rango = ref.watch(hostelReporteRangoProvider);
  if (repo == null) return const [];
  return repo.ingresosPorDia(desde: rango.desde, hasta: rango.hasta);
});

/// Top huéspedes.
final hostelTopHuespedesProvider =
    FutureProvider.autoDispose<List<TopHuesped>>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  final rango = ref.watch(hostelReporteRangoProvider);
  if (repo == null) return const [];
  return repo.topHuespedes(desde: rango.desde, hasta: rango.hasta);
});

/// Ingresos por grupo.
final hostelIngresosPorGrupoProvider =
    FutureProvider.autoDispose<List<IngresoPorGrupo>>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  final rango = ref.watch(hostelReporteRangoProvider);
  if (repo == null) return const [];
  return repo.ingresosPorGrupo(desde: rango.desde, hasta: rango.hasta);
});

/// Huéspedes diarios (check-ins, check-outs, en casa) con todos sus datos.
///
/// Usa un [Notifier] en lugar de [FutureProvider.autoDispose] para evitar que
/// el estado se destruya y se recree cada vez que cambian las dependencias
/// (lo que causaba el "titileo" de la lista). El rango se gestiona internamente
/// y solo se recarga cuando el usuario lo pide explícitamente.
class HostelHuespedesDiariosNotifier
    extends Notifier<AsyncValue<List<HuespedDiario>>> {
  @override
  AsyncValue<List<HuespedDiario>> build() {
    // Suscribirse al rango para que build() se re-ejecute cuando cambie.
    final rango = ref.watch(hostelReporteRangoProvider);
    // Se dispara la carga de forma asíncrona; el estado inicial es loading.
    _cargar(rango);
    return const AsyncValue.loading();
  }

  /// Carga los datos con el rango dado y actualiza el estado.
  Future<void> _cargar(ReporteRango rango) async {
    final repo = ref.watch(hostelReporteRepoProvider);
    if (repo == null) {
      state = const AsyncValue.data([]);
      return;
    }
    try {
      final datos = await repo.huespedesDiarios(
        desde: rango.desde,
        hasta: rango.hasta,
      );
      state = AsyncValue.data(datos);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  /// Recarga con el rango actual del provider.
  Future<void> recargar() async {
    final rango = ref.read(hostelReporteRangoProvider);
    state = const AsyncValue.loading();
    await _cargar(rango);
  }
}

final hostelHuespedesDiariosProvider =
    NotifierProvider<HostelHuespedesDiariosNotifier, AsyncValue<List<HuespedDiario>>>(
  HostelHuespedesDiariosNotifier.new,
);

/// Reservas vendidas/ocupadas durante un turno de hostelería.
final hostelReservasTurnoProvider =
    FutureProvider.autoDispose.family<List<ReservaTurnoResumen>, ({int sesionId, DateTime desde, DateTime hasta})>((ref, args) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  if (repo == null) return const [];
  return repo.reservasDelTurno(
    sesionId: args.sesionId,
    desde: args.desde,
    hasta: args.hasta,
  );
});

/// Sesión de turno por ID (para mostrar datos del turno en el historial).
/// Se usa para evitar anidar `ref.watch` dentro de un `FutureBuilder`, lo que
/// puede hacer que el historial se quede cargando indefinidamente.
final hostelSesionPorIdProvider =
    FutureProvider.family<HostelSesion?, int>((ref, sesionId) async {
  final repo = ref.watch(hostelTurnosRepoProvider);
  if (repo == null) return null;
  return repo.getSesionPorId(sesionId);
});

/// Reservas activas con ingreso dado pero cuenta pendiente.
final hostelCuentaPendienteProvider =
    FutureProvider.autoDispose<List<ReservaCuentaPendiente>>((ref) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  if (repo == null) return const [];
  return repo.reservasConCuentaPendiente();
});

/// Historial cronológico de pagos del turno.
final hostelPagosTurnoProvider = FutureProvider.autoDispose
    .family<List<PagoTurnoResumen>,
        ({int sesionId, DateTime desde, DateTime hasta})>((ref, args) async {
  final repo = ref.watch(hostelReporteRepoProvider);
  if (repo == null) return const [];
  return repo.pagosDelTurno(
    sesionId: args.sesionId,
    desde: args.desde,
    hasta: args.hasta,
  );
});
