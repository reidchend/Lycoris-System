enum HostelEstadoConexion {
  conectando,
  conectado,
  sinRed,
  servidorLento,
  servidorCaido,
  sinConfigurar,
}

class HostelConexionEstado {
  const HostelConexionEstado({
    required this.estado,
    this.mensaje,
    this.latencia,
    this.pendienteReintento = false,
  });

  final HostelEstadoConexion estado;
  final String? mensaje;
  final Duration? latencia;
  final bool pendienteReintento;

  bool get hayError => estado == HostelEstadoConexion.sinRed ||
      estado == HostelEstadoConexion.servidorLento ||
      estado == HostelEstadoConexion.servidorCaido ||
      estado == HostelEstadoConexion.sinConfigurar;

  HostelConexionEstado copyWith({
    HostelEstadoConexion? estado,
    String? mensaje,
    Duration? latencia,
    bool? pendienteReintento,
  }) {
    return HostelConexionEstado(
      estado: estado ?? this.estado,
      mensaje: mensaje ?? this.mensaje,
      latencia: latencia ?? this.latencia,
      pendienteReintento: pendienteReintento ?? this.pendienteReintento,
    );
  }
}

HostelEstadoConexion clasificarFalloConexionHosteleria(Object error) {
  final tipo = error.runtimeType.toString();
  final msg = error.toString().toLowerCase();
  if (tipo.contains('DbNotConfiguredError') ||
      msg.contains('base de datos no configurada')) {
    return HostelEstadoConexion.sinConfigurar;
  }
  if (tipo.contains('TimeoutException') ||
      msg.contains('tiempoagotado') ||
      msg.contains('timeout')) {
    return HostelEstadoConexion.servidorLento;
  }
  if (tipo.contains('SocketException') ||
      tipo.contains('ClientException') ||
      msg.contains('sin red') ||
      msg.contains('failed host lookup') ||
      msg.contains('network is unreachable') ||
      msg.contains('connection refused')) {
    return HostelEstadoConexion.sinRed;
  }
  return HostelEstadoConexion.servidorCaido;
}

String mensajeFalloConexionHosteleria(Object error) {
  final estado = clasificarFalloConexionHosteleria(error);
  switch (estado) {
    case HostelEstadoConexion.sinRed:
      return 'Sin conexión a internet. Revisá la red y tocá Reintentar.';
    case HostelEstadoConexion.servidorLento:
      return 'El servidor tarda en responder. Tocá Reintentar para volver a intentarlo.';
    case HostelEstadoConexion.sinConfigurar:
      return 'Base de datos no configurada. Revisá Configuración → Base de datos.';
    case HostelEstadoConexion.servidorCaido:
      return 'El servidor no respondió (túnel caído o 502). Tocá Reintentar.';
    case HostelEstadoConexion.conectando:
    case HostelEstadoConexion.conectado:
      return '';
  }
}
