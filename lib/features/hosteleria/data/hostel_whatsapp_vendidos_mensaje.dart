/// Mensajes del grupo de "habitaciones vendidas" de WhatsApp.
///
/// Se envía uno por cada check-in y por cada reservación pagada (al crearse
/// con anticipo o cuando un abono posterior completa el pago). El formato
/// sigue los ejemplos acordados con la administración:
///
/// ```
/// Hab20 35$ cancelado por pago móvil (33.251,69bs) Ref 1538 TLF 91
/// Hab07 *OP* 15$ cancelado por punto de venta (14.250,73bs)
/// Hab11 35$ PENDIENTE POR CANCELAR
/// ```
///
/// El mensaje de reservación omite el número de habitación (puede cambiar al
/// llegar el cliente) e incluye el tipo:
///
/// ```
/// *Reservación*
/// A nombre de Yusbelis Velázquez una habitación matrimonial 35$ cancelado
/// por pago móvil (33.222,70bs) Ref 3147 TLF 93
/// ```
library;

import 'metodo_pago_models.dart';
import 'vuelto_pago_models.dart';

/// Datos necesarios para armar el aviso de una habitación vendida.
class VentaHabitacionDatos {
  const VentaHabitacionDatos({
    this.habitacionNumero,
    this.tipoHabitacion = '',
    this.titularNombre = '',
    this.esOp = false,
    this.costoHabitacion = 0,
    this.entradaAnticipada = 0,
    this.colchonAdicional = 0,
    this.anticipoAplicado = 0,
    this.lineas = const [],
    this.saldoAFavorUsado = 0,
    this.saldoAFavorGenerado = 0,
    this.vuelto,
  });

  /// Número de la habitación. `null` en reservaciones (no se muestra).
  final String? habitacionNumero;
  final String tipoHabitacion;
  final String titularNombre;
  final bool esOp;
  final double costoHabitacion;
  final double entradaAnticipada;
  final double colchonAdicional;

  /// Porción del costo cubierta por anticipos de la reserva al hacer check-in.
  final double anticipoAplicado;
  final List<LineaPago> lineas;

  /// Saldo a favor que el cliente YA TENÍA y usó para pagar este check-in.
  final double saldoAFavorUsado;

  /// Saldo a favor que SE GENERÓ como resultado de este pago (monto recibido
  /// mayor al costo de la estancia y al vuelto entregado).
  final double saldoAFavorGenerado;

  final VueltoEntregado? vuelto;

  bool get _hayAdicionales =>
      entradaAnticipada > 0.005 || colchonAdicional > 0.005;

  double get _total =>
      costoHabitacion + entradaAnticipada + colchonAdicional;
}

/// Desglose de conceptos: `35$` o `40$ + entrada anticipada 5$ +
/// colchón adicional 3$`.
String _desglose(VentaHabitacionDatos d) {
  final partes = <String>['${fmtUsd(d.costoHabitacion)}\$'];
  if (d.entradaAnticipada > 0.005) {
    partes.add('+ entrada anticipada ${fmtUsd(d.entradaAnticipada)}\$');
  }
  if (d.colchonAdicional > 0.005) {
    partes.add('+ colchón adicional ${fmtUsd(d.colchonAdicional)}\$');
  }
  return partes.join(' ');
}

/// Descripción del pago: líneas de cobro, saldo a favor, anticipos o
/// "PENDIENTE POR CANCELAR". Con varios métodos, solo el primero lleva el
/// verbo "cancelado".
String _pago(VentaHabitacionDatos d) {
  final partes = <String>[];
  if (d.saldoAFavorUsado > 0.005) {
    partes.add(
        'cancelado con saldo a favor (${fmtUsd(d.saldoAFavorUsado)}\$)');
  }
  if (d.anticipoAplicado > 0.005 && d.lineas.isEmpty) {
    partes.add(
        'cancelado con anticipo de reserva (${fmtUsd(d.anticipoAplicado)}\$)');
  }
  for (final linea in d.lineas) {
    partes.add(_descripcionLinea(linea, conVerbo: partes.isEmpty));
  }
  if (partes.isEmpty) return 'PENDIENTE POR CANCELAR';
  return partes.join(' + ');
}

/// Descripción de una línea de cobro con TODOS los datos capturados del
/// método. [conVerbo] (primera parte del pago) antepone "cancelado por/con":
/// `cancelado por pago móvil (33.251,69bs) Ref 1538`; encadenando varios
/// pagos los siguientes quedan sin verbo: `+ pago móvil (…)`.
String _descripcionLinea(LineaPago l, {required bool conVerbo}) {
  final datos = _datosTexto(l);
  final sufijo = datos.isEmpty ? '' : ' $datos';
  if (l.metodo == MetodoPago.efectivo) {
    final recibido = double.tryParse(l.datos['monto_recibido'] ?? '') ??
        l.montoOriginal;
    final verbo = conVerbo ? 'cancelado con ' : 'con ';
    return '$verbo${fmtUsd(recibido)}\$ divisas$sufijo';
  }
  final nombre = _nombreMetodo(l.metodo);
  final verbo = conVerbo ? 'cancelado por ' : '';
  if (l.esBs) {
    return '$verbo$nombre (${fmtBs(l.montoOriginal)}bs)$sufijo';
  }
  return '$verbo$nombre (${fmtUsd(l.montoUsd)}\$)$sufijo';
}

String _nombreMetodo(String codigo) => switch (codigo) {
      MetodoPago.pagoMovilBs => 'pago móvil',
      MetodoPago.puntoVentaBs => 'punto de venta',
      MetodoPago.transferenciaBs => 'transferencia',
      MetodoPago.efectivoBs => 'efectivo en bolívares',
      MetodoPago.zelle => 'Zelle',
      MetodoPago.binance => 'Binance',
      _ => MetodoPago.nombreDe(codigo).toLowerCase(),
    };

/// Etiquetas cortas de los datos capturados, en orden fijo.
const _ordenDatos = [
  'referencia',
  'telefono',
  'cedula',
  'banco',
  'titular',
  'correo',
  'ultimos_digitos',
];

const _etiquetasDatos = <String, String>{
  'referencia': 'Ref',
  'telefono': 'TLF',
  'cedula': 'CI',
  'banco': 'Banco',
  'titular': 'Titular',
  'correo': 'Correo',
  'ultimos_digitos': 'Tarjeta',
};

String _datosTexto(LineaPago l) {
  final partes = <String>[];
  for (final key in _ordenDatos) {
    final valor = (l.datos[key] ?? '').trim();
    if (valor.isEmpty) continue;
    partes.add('${_etiquetasDatos[key]} $valor');
  }
  return partes.join(' ');
}

/// Aviso de check-in: habitación vendida.
String mensajeCheckinVendido(VentaHabitacionDatos d) {
  final sb = StringBuffer();
  final prefijo =
      d.habitacionNumero != null ? 'Hab${d.habitacionNumero}' : 'Habitación';
  final op = d.esOp ? ' *OP*' : '';
  sb.write('$prefijo$op ${_desglose(d)}');
  if (d._hayAdicionales) {
    sb.write('\nTOTAL A CANCELAR ${fmtUsd(d._total)}\$ ${_pago(d)}');
  } else {
    sb.write(' ${_pago(d)}');
  }
  final v = d.vuelto;
  if (v != null && v.tieneVuelto) {
    sb.write('\nSe entrego vuelto ${v.textoVuelto(marcar: true)}');
  }
  if (d.saldoAFavorGenerado > 0.005) {
    sb.write('\nSaldo a favor: ${fmtUsd(d.saldoAFavorGenerado)}\$');
  }
  return sb.toString();
}

/// `true` si un aviso de check-in estaría cubierto ÚNICAMENTE por el
/// anticipo de una reserva (sin cobros nuevos ni saldo a favor en esta
/// operación), es decir, produciría exactamente un mensaje repetitivo del
/// tipo `Hab05 35$ cancelado con anticipo de reserva (35$)`.
///
/// Ese pago ya se avisó al grupo con `*Reservación*` cuando se registró o
/// completó el anticipo, por lo que al hacer el check-in no se reenvía.
/// En cambio, si el cliente paga algo adicional al ingresar (resto, colchón,
/// etc.), el aviso de check-in SÍ se envía.
bool esCheckinCubiertoSoloPorAnticipo(VentaHabitacionDatos d) =>
    d.anticipoAplicado > 0.005 &&
    d.lineas.isEmpty &&
    d.saldoAFavorUsado <= 0.005;

/// Aviso de reservación pagada (sin número de habitación: puede cambiar).
String mensajeReservaPagada(VentaHabitacionDatos d) {
  final sb = StringBuffer('*Reservación*\n');
  final titular = d.titularNombre.trim();
  final tipo = d.tipoHabitacion.trim();
  final quien = titular.isEmpty ? '' : 'A nombre de $titular ';
  final hab = tipo.isEmpty ? 'una habitación' : 'una habitación $tipo';
  sb.write('$quien$hab ${_desglose(d)}');
  if (d._hayAdicionales) {
    sb.write('\nTOTAL A CANCELAR ${fmtUsd(d._total)}\$ ${_pago(d)}');
  } else {
    sb.write(' ${_pago(d)}');
  }
  return sb.toString();
}

/// Datos para armar el aviso de renovación de estancia.
class RenovacionEstanciaDatos {
  const RenovacionEstanciaDatos({
    required this.habitacionNumero,
    required this.titularNombre,
    required this.noches,
    required this.costoNoche,
    required this.salidaAnterior,
    required this.nuevaSalida,
    required this.estaPagado,
    this.detallesPago,
  });

  final String habitacionNumero;
  final String titularNombre;
  final int noches;
  final double costoNoche;
  final DateTime salidaAnterior;
  final DateTime nuevaSalida;
  final bool estaPagado;

  /// Detalles del pago ya formateados (método + referencia, TLF, etc.), solo
  /// cuando `estaPagado` es true y se pagó en el momento de la renovación.
  final String? detallesPago;

  double get costoTotal => costoNoche * noches;
}

String _fmtRenovacion(DateTime d) {
  String p(int v) => v.toString().padLeft(2, '0');
  return '${p(d.day)}/${p(d.month)}/${d.year}';
}

/// Extrae los detalles de pago (referencia, teléfono, banco, etc.) de las
/// notas narradas de `hosteleria_pagos.notas`.
///
/// Las notas usan el formato de `notasDeLineaPago`:
/// `Monto · Número de referencia: 1234 · Teléfono emisor: 0412... · ...`
/// y se devuelven con las etiquetas cortas del grupo de WhatsApp:
/// `Ref 1234 TLF 0412... Banco: Banesco`.
///
/// Retorna `''` cuando no hay notas ni detalles aprovechables.
String detallesPagoDesdeNotas(String? notas) {
  if (notas == null || notas.trim().isEmpty) return '';

  final datos = <String, String>{};

  // Etiquetas largas usadas en `notasDeLineaPago` (metodo_pago_models.dart)
  final etiquetasLargas = {
    'Número de referencia:': 'referencia',
    'Teléfono emisor:': 'telefono',
    'Cédula del emisor:': 'cedula',
    'Banco emisor:': 'banco',
    'Nombre del titular:': 'titular',
    'Correo de la cuenta:': 'correo',
    'Últimos 4 dígitos de la tarjeta:': 'ultimos_digitos',
  };

  // Las notas están separadas por " · "; cada trozo puede ser una etiqueta.
  final partes = notas.split(' · ');
  for (final parte in partes) {
    final trimmed = parte.trim();
    for (final entry in etiquetasLargas.entries) {
      if (trimmed.startsWith(entry.key)) {
        datos[entry.value] = trimmed.substring(entry.key.length).trim();
        break;
      }
    }
  }

  if (datos.isEmpty) return '';

  final resultado = <String>[];
  final orden = [
    'referencia',
    'telefono',
    'cedula',
    'banco',
    'titular',
    'correo',
    'ultimos_digitos',
  ];
  final etiquetasCortas = {
    'referencia': 'Ref',
    'telefono': 'TLF',
    'cedula': 'CI',
    'banco': 'Banco',
    'titular': 'Titular',
    'correo': 'Correo',
    'ultimos_digitos': 'Tarjeta',
  };

  for (final key in orden) {
    final valor = datos[key];
    if (valor != null && valor.isNotEmpty) {
      resultado.add('${etiquetasCortas[key]} $valor');
    }
  }

  return resultado.join(' ');
}

/// Aviso de renovación de estancia (grupo de habitaciones vendidas).
///
/// Sigue el mismo formato de línea única que los mensajes de check-in y
/// reservación pagada, incluyendo los detalles del pago cuando los hay,
/// p. ej.:
///
/// ```
/// Hab05 35$ renovación 1 noche (29/12/2026 → 30/12/2026) PENDIENTE POR CANCELAR
/// Hab05 35$ renovación 1 noche (29/12/2026 → 30/12/2026) cancelado · pago móvil Ref 1538 TLF 91
/// ```
String mensajeRenovacionEstancia(RenovacionEstanciaDatos d) {
  final sb = StringBuffer();
  sb.write('Hab${d.habitacionNumero} ');
  sb.write('${fmtUsd(d.costoTotal)}\$ ');
  sb.write('renovación ${d.noches} noche${d.noches > 1 ? 's' : ''} ');
  sb.write('(${_fmtRenovacion(d.salidaAnterior)} → ${_fmtRenovacion(d.nuevaSalida)}) ');
  if (d.estaPagado && d.detallesPago != null) {
    sb.write('cancelado · ${d.detallesPago}');
  } else {
    sb.write('PENDIENTE POR CANCELAR');
  }
  return sb.toString();
}
