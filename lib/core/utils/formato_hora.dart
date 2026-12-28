/// Formato de hora en 12 horas con AM/PM.
///
/// Centraliza el formato de hora para que toda la app muestre la misma
/// representación (ej: `03:30 PM`) en lugar de 24 horas (`15:30`).
library;

import 'package:intl/intl.dart';

/// Hora en 12 horas con AM/PM (ej: `03:30 PM`).
String formatoHora(DateTime d) => DateFormat('hh:mm a').format(d);

/// Fecha y hora en 12 horas con AM/PM (ej: `21/12/2026 03:30 PM`).
String formatoFechaHora(DateTime d) =>
    DateFormat('dd/MM/yyyy hh:mm a').format(d);

/// Fecha corta y hora en 12 horas con AM/PM (ej: `21/12 03:30 PM`).
String formatoFechaHoraCorta(DateTime d) =>
    DateFormat('dd/MM hh:mm a').format(d);
