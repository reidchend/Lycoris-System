/// Vuelto entregado al cliente al cobrar en divisas.
///
/// Cuando el cliente cancela en dólares y sobra efectivo, el recepcionista
/// puede entregar el vuelto desde el dinero de las ventas o desde la caja
/// chica, en divisas o en bolívares. El vuelto entregado en bolívares es una
/// compra de divisa y se marca como tal en los avisos y en las notas del pago.
library;

/// Fuentes posibles del vuelto entregado.
abstract final class FuenteVuelto {
  static const cajaChica = 'caja chica';
  static const ventas = 'ventas';

  static const opciones = [cajaChica, ventas];
}

/// Vuelto entregado al cliente (componentes en divisas y en bolívares).
class VueltoEntregado {
  const VueltoEntregado({
    this.divisasUsd = 0,
    this.fuenteDivisas = FuenteVuelto.cajaChica,
    this.bolivaresBs = 0,
    this.fuenteBs = FuenteVuelto.cajaChica,
    this.tasa = 0,
  });

  /// Efectivo en dólares entregado como vuelto.
  final double divisasUsd;

  /// Fuente del vuelto en divisas: `caja chica` o `ventas`.
  final String fuenteDivisas;

  /// Efectivo en bolívares entregado como vuelto.
  final double bolivaresBs;

  /// Fuente del vuelto en bolívares: `caja chica` o `ventas`.
  final String fuenteBs;

  /// Tasa de cambio usada para mostrar el equivalente en divisas del vuelto
  /// en bolívares (0 si no se conoce).
  final double tasa;

  bool get tieneVuelto => divisasUsd > 0.005 || bolivaresBs > 0.005;

  /// Texto plano para las notas de `hosteleria_pagos` (auditoría).
  String notasDeVuelto() => 'Vuelto: ${textoVuelto()}';

  /// Descripción del vuelto. [marcar] envuelve las fuentes y la marca de
  /// compra de divisa en asteriscos de WhatsApp.
  String textoVuelto({bool marcar = false}) {
    String f(String fuente) => marcar ? '*$fuente*' : fuente;
    final partes = <String>[];
    if (divisasUsd > 0.005) {
      partes.add('${fmtUsd(divisasUsd)}\$ divisas ${f(fuenteDivisas)}');
    }
    if (bolivaresBs > 0.005) {
      final equiv = tasa > 0 ? '${fmtUsd(bolivaresBs / tasa)}\$ ' : '';
      partes.add('${equiv}efectivo bolivares (${fmtBs(bolivaresBs)}Bs) '
          '${f('$fuenteBs compra de divisa')}');
    }
    return partes.join(' + ');
  }
}

/// Formatea un monto en dólares sin ceros sobrantes: 35 → `35`,
/// 3.5 → `3.5`, 1.29 → `1.29`.
String fmtUsd(double v) {
  final redondeado = v.roundToDouble();
  if ((v - redondeado).abs() < 0.005) return redondeado.toStringAsFixed(0);
  var s = v.toStringAsFixed(2);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s;
}

/// Extrae el monto de vuelto en dólares desde las notas del pago.
///
/// Las notas contienen algo como: `Vuelto: 45$ divisas caja chica`
/// o `Vuelto: 20$ efectivo bolivares (18.000Bs) *caja chica* compra de divisa`.
///
/// Retorna el monto en USD (0 si no hay vuelto en divisas o no se encuentra).
double montoVueltoDesdeNotas(String? notas) {
  if (notas == null || notas.trim().isEmpty) return 0;
  final m = RegExp(r'Vuelto:\s*([\d,.]+)\s*\$').firstMatch(notas);
  if (m == null) return 0;
  final texto = m.group(1)!.replaceAll('.', '').replaceAll(',', '.');
  return double.tryParse(texto) ?? 0;
}

/// Formatea un monto en bolívares con punto de miles y coma decimal:
/// 33251.69 → `33.251,69`; 3300 → `3.300`.
String fmtBs(double v) {
  final negativo = v < 0;
  final abs = v.abs();
  final entero = abs.floor();
  final centavos = ((abs - entero) * 100).round();
  final enteroStr = entero
      .toString()
      .replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'),
        (m) => '${m[1]}.',
      );
  // Con centavos se muestran siempre dos decimales (33.222,70bs); sin
  // centavos, solo el entero (14.240bs).
  final frac = centavos > 0 ? ',${centavos.toString().padLeft(2, '0')}' : '';
  return '${negativo ? '-' : ''}$enteroStr$frac';
}
