/// Reglas operativas de la posada para el cálculo de salidas.
///
/// La salida siempre es a las 12:00 del día que corresponda:
/// - Llegadas antes de las 06:00 salen a las 12:00 del mismo día.
/// - Llegadas entre 06:00 y 12:00 pueden usar "entrada anticipada" y salir
///   a las 12:00 del día siguiente, con cargo configurado por tipo.
/// - Llegadas desde las 12:00 salen a las 12:00 del día siguiente.
library;

const int horaCorteSalida = 12;
const int horaUmbralAnticipada = 6;

/// Cargo fijo por colchón adicional en la estancia (o reserva) que lo solicita.
const double costoColchonAdicional = 10.0;

/// Resultado de aplicar la regla de salida a una hora de llegada.
class CalculoSalidaEstancia {
  const CalculoSalidaEstancia({
    required this.entrada,
    required this.salidaBase,
    required this.salidaConAnticipada,
    required this.permiteAnticipada,
  });

  final DateTime entrada;

  /// Salida sin cargo adicional: 12:00 del mismo día si llegó antes del
  /// mediodía; 12:00 del día siguiente si llegó después.
  final DateTime salidaBase;

  /// Salida al día siguiente a las 12:00 (entrada anticipada).
  final DateTime salidaConAnticipada;

  /// `true` cuando la llegada está entre 06:00 y 12:00.
  final bool permiteAnticipada;

  bool get esMadrugada =>
      entrada.hour < horaUmbralAnticipada &&
      !entrada.isBefore(DateTime(entrada.year, entrada.month, entrada.day));

  /// Salida por defecto: se ofrece la anticipada cuando aplica.
  DateTime get salida => permiteAnticipada ? salidaConAnticipada : salidaBase;

  /// Noches a cobrar por defecto para la estancia inicial.
  int get noches => nochesEntre(entrada, salida);
}

/// Ancla cualquier fecha a la hora operativa de salida (12:00).
DateTime anclarSalidaMediodia(DateTime fecha) =>
    DateTime(fecha.year, fecha.month, fecha.day, horaCorteSalida);

/// Calcula la salida operativa a partir de la hora real de llegada.
CalculoSalidaEstancia calcularSalidaEstancia(DateTime entrada) {
  final mediodia = DateTime(
    entrada.year,
    entrada.month,
    entrada.day,
    horaCorteSalida,
  );
  final umbral = DateTime(
    entrada.year,
    entrada.month,
    entrada.day,
    horaUmbralAnticipada,
  );
  final permiteAnticipada =
      !entrada.isBefore(umbral) && entrada.isBefore(mediodia);

  return CalculoSalidaEstancia(
    entrada: entrada,
    salidaBase: entrada.isBefore(mediodia)
        ? mediodia
        : mediodia.add(const Duration(days: 1)),
    salidaConAnticipada: mediodia.add(const Duration(days: 1)),
    permiteAnticipada: permiteAnticipada,
  );
}

/// Salida efectiva según la opción elegida por recepción.
///
/// Antes de las 06:00 y desde las 12:00 no hay opción: se respeta la regla.
/// Entre 06:00 y 12:00, rechazar la anticipada deja la salida a las 12:00 del
/// mismo día; aceptarla (por defecto) la deja al día siguiente a las 12:00.
DateTime salidaParaEstancia({
  required DateTime entrada,
  required DateTime fechaSalidaSolicitada,
  bool? aceptaAnticipada,
}) {
  final calculo = calcularSalidaEstancia(entrada);
  if (calculo.esMadrugada) return calculo.salidaBase;
  if (calculo.permiteAnticipada && aceptaAnticipada == false) {
    return calculo.salidaBase;
  }
  final salida = anclarSalidaMediodia(fechaSalidaSolicitada);
  final minima = calculo.permiteAnticipada
      ? calculo.salidaConAnticipada
      : calculo.salidaBase;
  return salida.isBefore(minima) ? minima : salida;
}

/// Noches a cobrar entre la llegada y la salida operativa (mínimo 1).
int nochesEntre(DateTime entrada, DateTime salida) {
  final dias = diaDe(salida).difference(diaDe(entrada)).inDays;
  return dias < 1 ? 1 : dias;
}

/// Nueva salida al renovar [noches]: siempre anclada a las 12:00.
DateTime salidaRenovada(DateTime salidaActual, int noches) =>
    anclarSalidaMediodia(salidaActual).add(Duration(days: noches));

DateTime diaDe(DateTime fecha) => DateTime(fecha.year, fecha.month, fecha.day);
