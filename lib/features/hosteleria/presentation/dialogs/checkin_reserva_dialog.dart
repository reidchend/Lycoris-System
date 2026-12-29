import 'package:flutter/material.dart';

import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/models/pos_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/cuenta_models.dart';
import '../../data/hostel_cuentas_repository.dart';
import '../../data/hostel_estancia_calculos.dart';
import '../../data/hostel_whatsapp_avisos.dart';
import '../../data/hostel_whatsapp_vendidos_mensaje.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../../data/vuelto_pago_models.dart';
import '../forms/huesped_draft.dart';
import '../widgets/checkin_acompanantes_seccion.dart';
import '../widgets/checkin_cliente_seccion.dart';
import '../widgets/checkin_entrada_anticipada_seccion.dart';
import '../widgets/checkin_estadia_seccion.dart';
import '../widgets/checkin_pago_paso.dart';
import '../widgets/checkin_seccion_ui.dart';
import '../widgets/huesped_form.dart';
import '../widgets/reserva_pago_anticipado_seccion.dart';
import 'acompanante_dialog.dart';
import 'aviso_reserva_futura_dialog.dart';
import 'grupo_form_dialog.dart';
import 'tasa_cambio_dialog.dart';
import 'vehiculo_dialog.dart';

/// Modo de operación del diálogo de estancia.
enum CheckinModo {
  /// Crear una reserva a futuro (sin ocupar la habitación).
  reserva,

  /// Check-in directo (sin reserva previa): ocupa de inmediato.
  checkinDirecto,

  /// Check-in a partir de una reserva existente.
  checkinDesdeReserva,
}

/// Diálogo orquestador de reserva/check-in con datos completos del titular,
/// acompañantes (limitados por la capacidad del tipo de habitación) y
/// vehículos. Retorna `true` si se guardó.
///
/// La UI por secciones vive en `presentation/widgets/checkin_*.dart`; este
/// archivo conserva el estado y las operaciones (guardar cliente, preparar
/// el cobro, confirmar la estancia).
Future<bool> showCheckinReservaDialog(
  BuildContext context, {
  required HosteleriaRepository repo,
  required List<Habitacion> habitaciones,
  CheckinModo modo = CheckinModo.reserva,
  Habitacion? habitacionFija,
  HostelReserva? reservaExistente,
  HostelHuesped? titularExistente,
  void Function(HostelReserva reserva)? onReservaCreada,

  /// Se invoca cuando se concreta un check-in (directo o desde reserva) para
  /// avisar al grupo de habitaciones vendidas por WhatsApp. No se invoca si
  /// el check-in se cubre únicamente con el anticipo ya avisado de la reserva.
  void Function(HostelReserva reserva, VentaHabitacionDatos datos)?
      onCheckinRealizado,

  /// Se invoca cuando una reserva nace pagada (anticipo) para avisar al
  /// grupo de habitaciones vendidas.
  void Function(HostelReserva reserva, VentaHabitacionDatos datos)?
      onReservaPagadaCreada,
}) async {
  if (modo != CheckinModo.reserva) {
    Habitacion? habitacion = habitacionFija;
    if (habitacion == null && reservaExistente != null) {
      for (final h in habitaciones) {
        if (h.id == reservaExistente.habitacionId) {
          habitacion = h;
          break;
        }
      }
    }
    final habitacionId = habitacion?.id ?? reservaExistente?.habitacionId;
    if (habitacionId != null) {
      List<HostelReserva> futuras = const [];
      try {
        futuras = await repo.getReservasFuturasDeHabitacion(
          habitacionId,
          excluirReservaId: reservaExistente?.id,
        );
      } catch (_) {
        // Si no se pueden consultar, no se bloquea el check-in.
        futuras = const [];
      }
      if (!context.mounted) return false;
      
      // Filtrar solo reservas para mañana (no para fechas futuras lejanas)
      final hoy = DateTime.now();
      final manana = DateTime(hoy.year, hoy.month, hoy.day + 1);
      final reservasManana = futuras.where((r) {
        final fechaIngreso = r.fechaIngreso;
        return fechaIngreso.year == manana.year &&
            fechaIngreso.month == manana.month &&
            fechaIngreso.day == manana.day;
      }).toList();
      
      if (reservasManana.isNotEmpty) {
        final numero = habitacion?.numero ??
            reservaExistente?.habitacionNumero ??
            '#$habitacionId';
        await showAvisoReservaFuturaDialog(
          context,
          habitacionNumero: numero,
          reservas: reservasManana,
        );
        if (!context.mounted) return false;
      }
    }
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _CheckinReservaDialog(
      repo: repo,
      habitaciones: habitaciones,
      modo: modo,
      habitacionFija: habitacionFija,
      reservaExistente: reservaExistente,
      titularExistente: titularExistente,
      onReservaCreada: onReservaCreada,
      onCheckinRealizado: onCheckinRealizado,
      onReservaPagadaCreada: onReservaPagadaCreada,
    ),
  );
  return ok ?? false;
}

class _CheckinReservaDialog extends StatefulWidget {
  const _CheckinReservaDialog({
    required this.repo,
    required this.habitaciones,
    required this.modo,
    this.habitacionFija,
    this.reservaExistente,
    this.titularExistente,
    this.onReservaCreada,
    this.onCheckinRealizado,
    this.onReservaPagadaCreada,
  });

  final HosteleriaRepository repo;
  final List<Habitacion> habitaciones;
  final CheckinModo modo;
  final Habitacion? habitacionFija;
  final HostelReserva? reservaExistente;
  final HostelHuesped? titularExistente;

  /// Se invoca solo cuando se crea una reserva nueva a futuro (no un check-in),
  /// para avisar al grupo de Hostelería por WhatsApp.
  final void Function(HostelReserva reserva)? onReservaCreada;

  /// Aviso al grupo de habitaciones vendidas tras un check-in concretado.
  final void Function(HostelReserva reserva, VentaHabitacionDatos datos)?
      onCheckinRealizado;

  /// Aviso al grupo de habitaciones vendidas cuando la reserva nace pagada.
  final void Function(HostelReserva reserva, VentaHabitacionDatos datos)?
      onReservaPagadaCreada;

  @override
  State<_CheckinReservaDialog> createState() => _CheckinReservaDialogState();
}

class _CheckinReservaDialogState extends State<_CheckinReservaDialog> {
  Habitacion? _habitacion;
  HuespedDraft _titular = HuespedDraft();
  final List<HuespedDraft> _acompanantes = [];
  final List<HostelVehiculoInput> _vehiculos = [];
  bool _colchonAdicional = false;
  late DateTime _ingreso;
  late DateTime _salida;
  ModalidadEstancia _modalidad = ModalidadEstancia.noche;
  int _bloqueHoras = 3;
  int _noches = 1;

  /// Entrada anticipada (llegada 06:00-12:00): salida al día siguiente a las
  /// 12:00 con cargo por tipo. La excepción conserva la salida pero no cobra.
  bool _entradaAnticipada = true;
  bool _excepcionAnticipada = false;
  double _costoAnticipada = 0;

  /// Grupo de habitaciones al que se asignará esta estancia (opcional).
  int? _grupoId;
  List<HostelGrupo> _grupos = const [];
  bool _cargandoGrupos = false;
  bool _cargado = false;
  bool _guardando = false;
  String _error = '';

  /// 1 = datos de los clientes; 2 = pago de la habitación (solo check-in).
  int _paso = 1;
  // En check-in: primero se guardan los datos del cliente y luego se habilitan
  // "Siguiente" (cobrar) y "Finalizar" (dejar pendiente).
  bool _datosClienteGuardados = false;
  bool _cargandoPago = false;
  List<MetodoPago> _metodosPago = const [MetodoPago.efectivoPorDefecto];
  List<LineaPago> _lineas = const [];
  double _tasaCambio = 0;
  String _tasaActualizadaEn = '';
  double _costoHabitacion = 0;

  /// Estado de pago previo de una reserva existente (anticipos entregados).
  ReservaPagoInfo? _infoPagoReserva;

  /// Selección del checkbox "Dejar reserva paga" al crear una reserva nueva.
  AnticipoReservaSeleccion _anticipoReserva = const AnticipoReservaSeleccion(
    activo: false,
    lineas: [],
    usarSaldoFavor: false,
    favorDisponible: 0,
  );

  /// Saldos pendientes de estancias anteriores del titular.
  List<CuentaItem> _pendientesAnteriores = const [];
  bool _usarSaldoFavor = false;
  final Set<int> _deudasAnterioresSeleccionadas = <int>{};
  bool _buscandoDocumento = false;

  /// Vuelto entregado al cliente (solo check-in con cobro en divisas).
  VueltoEntregado? _vuelto;

  /// `true` si el error actual proviene del buscador de documento y debe
  /// mostrarse junto a ese campo (en vez de junto al botón de confirmar).
  bool _errorCliente = false;

  /// Campo de documento del buscador (reserva nueva y check-in directo).
  final TextEditingController _docCtrl = TextEditingController();

  /// Tipo de documento seleccionado en el buscador.
  String _tipoDoc = DocumentoTipo.cedula;

  /// `true` cuando ya se buscó el cliente y se puede mostrar el resto del
  /// formulario. En modos con titular/reserva previa arranca en `true`.
  bool _clienteListo = false;

  /// `true` si el documento buscado pertenece a un cliente ya registrado.
  bool _clienteExistente = false;

  /// Fuerza la reconstrucción de `HuespedForm` al reemplazar el draft.
  int _formVersion = 0;

  bool get _ocupaAhora => widget.modo != CheckinModo.reserva;
  bool get _esCheckin => widget.modo != CheckinModo.reserva;

  double get _totalLineas =>
      _lineas.fold<double>(0, (sum, linea) => sum + linea.montoUsd);

  Iterable<CuentaItem> get _deudasAnteriores =>
      _pendientesAnteriores.where((c) => c.esDeuda && c.saldoPendiente > 0.005);

  double get _deudaAnterior => _deudasAnteriores
      .where((c) => _deudasAnterioresSeleccionadas.contains(c.id))
      .fold(0.0, (sum, c) => sum + c.saldoPendiente);

  CalculoSalidaEstancia get _calculoSalida => calcularSalidaEstancia(_ingreso);

  bool get _permiteAnticipada =>
      _modalidad == ModalidadEstancia.noche && _calculoSalida.permiteAnticipada;

  double get _cargoAnticipada =>
      _permiteAnticipada && _entradaAnticipada && !_excepcionAnticipada
          ? _costoAnticipada
          : 0;

  double get _favorAnterior => _pendientesAnteriores
      .where((c) => c.esFavor)
      .fold(0.0, (sum, c) => sum + c.saldoPendiente);

  double get _baseHabitacion {
    return _modalidad == ModalidadEstancia.noche
        ? _costoHabitacion * (_noches < 1 ? 1 : _noches)
        : _costoHabitacion;
  }

  double get _colchonMonto => _colchonAdicional ? costoColchonAdicional : 0.0;

  double get _costoHabitacionConColchon => _baseHabitacion + _colchonMonto;

  double get _yaPagadoReservaBruto =>
      widget.modo == CheckinModo.checkinDesdeReserva
          ? (_infoPagoReserva?.pagado ?? 0.0)
          : 0.0;

  /// Lo que falta de habitación (+ colchón) después de descontar los anticipos.
  double get _pendienteHabitacion {
    final resto = _costoHabitacionConColchon - _yaPagadoReservaBruto;
    return resto < 0 ? 0.0 : resto;
  }

  /// Porción del anticipo que realmente cubre el costo actual de habitación
  /// (por ejemplo si quitó el colchón, el exceso queda a favor y aquí solo se
  /// descuenta lo que cubre la estancia).
  double get _yaPagadoAplicado =>
      _costoHabitacionConColchon - _pendienteHabitacion;

  /// Costo pendiente de habitación (descontando anticipos) + entrada
  /// anticipada + deudas anteriores seleccionadas.
  double get _montoBase {
    return _pendienteHabitacion + _cargoAnticipada + _deudaAnterior;
  }

  /// Saldo a favor que se aplicará al cobro actual (sin pasarse del total).
  double get _creditoFavor {
    if (!_usarSaldoFavor) return 0;
    return _favorAnterior < _montoBase ? _favorAnterior : _montoBase;
  }

  /// Monto que debe cubrirse con los cobros del paso 2.
  double get _totalAPagar {
    final total = _montoBase - _creditoFavor;
    return total < 0 ? 0 : total;
  }

  double get _costoEstanciaActual =>
      _costoHabitacionConColchon + _cargoAnticipada;

  int get _capacidad => _habitacion?.maxPersonas ?? 1;
  int get _personas => 1 + _acompanantes.length;
  bool get _puedeAgregar => _personas < _capacidad;

  /// Focus para el campo de documento del buscador.
  final FocusNode _docFocus = FocusNode();

  /// El buscador por documento se usa siempre que se crea una estancia nueva
  /// (reserva o check-in directo). Al editar una reserva existente o recibir
  /// un titular ya cargado, se mantiene el formulario completo como antes.
  bool get _usarBuscadorDocumento =>
      widget.reservaExistente == null && widget.titularExistente == null;

  @override
  void initState() {
    super.initState();
    _ingreso = DateTime.now();
    _salida = _calculoSalida.salida;
    _clienteListo = !_usarBuscadorDocumento;
    _clienteExistente = widget.titularExistente != null;
    final t = widget.titularExistente;
    if (t != null) {
      _docCtrl.text = t.documento ?? '';
      _tipoDoc = t.tipoDocumento ?? DocumentoTipo.cedula;
    }
    _init();
    // Dar foco al documento cuando el primer paso es identificar al cliente.
    if (_usarBuscadorDocumento) {
      Future.delayed(Duration.zero, () => _docFocus.requestFocus());
    }
  }

  @override
  void dispose() {
    _docCtrl.dispose();
    _docFocus.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final r = widget.reservaExistente;
    if (widget.habitacionFija != null) {
      _habitacion = widget.habitacionFija;
    } else if (r != null) {
      final match =
          widget.habitaciones.where((h) => h.id == r.habitacionId).toList();
      _habitacion = match.isEmpty ? null : match.first;
    }
    if (r != null) {
      final hacerCheckin = widget.modo == CheckinModo.checkinDesdeReserva;
      // En check-in manda la hora real de llegada; al editar una reserva se
      // conservan las fechas previstas.
      _ingreso =
          hacerCheckin ? (r.horaEntrada ?? DateTime.now()) : r.fechaIngreso;
      _salida = hacerCheckin
          ? anclarSalidaMediodia(r.fechaSalida)
          : r.salidaOperativa;
      _modalidad = r.modalidad;
      _bloqueHoras = r.bloqueHoras ?? 3;
      _colchonAdicional = r.colchonAdicional;
      _entradaAnticipada = hacerCheckin ? true : r.entradaAnticipada;
      _excepcionAnticipada = hacerCheckin ? false : r.excepcionAnticipada;
      _noches = nochesEntre(_ingreso, _salida);
      try {
        _infoPagoReserva = await widget.repo.cuentas.infoPagoReserva(r.id);
      } catch (_) {
        _infoPagoReserva = null;
      }
      try {
        var huesped = widget.titularExistente;
        huesped ??= await widget.repo.getHuespedById(r.huespedId);
        if (huesped != null) {
          _titular = HuespedDraft.desde(huesped);
          _docCtrl.text = huesped.documento ?? '';
          _tipoDoc = huesped.tipoDocumento ?? DocumentoTipo.cedula;
        }
        final personas = await widget.repo.getPersonasDeReserva(r.id);
        for (final p in personas) {
          if (p.rol == 'titular') continue;
          final h = p.huesped;
          if (h != null) _acompanantes.add(HuespedDraft.desde(h));
        }
        final vehiculos = await widget.repo.getVehiculosDeReserva(r.id);
        _vehiculos.addAll(vehiculos
            .map((v) => HostelVehiculoInput(placa: v.placa, modelo: v.modelo)));
      } catch (e) {
        _error = 'No se pudieron cargar los datos: $e';
      }
    }
    // El grupo se pinta con el diálogo: la carga se hace aparte para no
    // bloquear el formulario si la tabla aún no existe o la BD tarda.
    _grupoId = r?.grupoId;
    if (!mounted) return;
    setState(() => _cargado = true);
    // No bloquea la apertura del formulario. Solo hace falta desde el paso 1
    // en "Nueva reserva", donde se sugiere el total para el anticipo; en
    // check-in las tarifas se cargan en _siguiente() como siempre.
    if (widget.modo == CheckinModo.reserva) {
      _cargarCostoEstancia();
    }
    _cargarGrupos();
  }

  /// Carga las tarifas vigentes de la habitación/modalidad seleccionada para
  /// calcular desde el paso 1 el importe de la reserva (incluido el anticipo).
  Future<void> _cargarCostoEstancia() async {
    final habId = _habitacion?.id;
    if (habId == null) return;
    try {
      final costo =
          await widget.repo.costoPorHabitacion(habId, modalidad: _modalidad);
      final costoAnticipada =
          await widget.repo.costoAnticipadoPorHabitacion(habId);
      if (!mounted || _habitacion?.id != habId) return;
      setState(() {
        _costoHabitacion = costo;
        _costoAnticipada = costoAnticipada;
      });
    } catch (_) {
      // Si la tarifa no se pudo leer se conserva la que hubiera.
    }
  }

  Future<void> _cargarGrupos() async {
    try {
      final grupos = await widget.repo.getGrupos();
      if (!mounted) return;
      setState(() {
        _grupos = grupos;
        if (_grupoId != null && grupos.every((g) => g.id != _grupoId)) {
          _grupoId = null;
        }
      });
    } catch (_) {
      // Si la tabla de grupos aún no existe, se omite el selector.
      if (!mounted) return;
      setState(() => _grupos = const []);
    }
  }

  /// Busca un huésped por número de documento en la base de datos.
  Future<void> _buscarHuespedPorDocumento() async {
    final doc = _docCtrl.text.trim();
    if (doc.isEmpty) {
      setState(() {
        _errorCliente = true;
        _error = 'Escriba el número de documento del cliente.';
      });
      _docFocus.requestFocus();
      return;
    }
    setState(() {
      _buscandoDocumento = true;
      _errorCliente = false;
      _error = '';
    });
    try {
      final huesped = await widget.repo.buscarHuespedPorDocumento(doc);
      if (!mounted) return;
      setState(() {
        _buscandoDocumento = false;
        _clienteListo = true;
        _formVersion++;
        if (huesped != null) {
          // Encontrado: precargar todos sus datos.
          _titular = HuespedDraft.desde(huesped);
          _tipoDoc = huesped.tipoDocumento ?? DocumentoTipo.cedula;
          _clienteExistente = true;
        } else {
          // No encontrado: conservar el documento escrito y pedir el resto.
          _titular = HuespedDraft()
            ..tipoDocumento = _tipoDoc
            ..numeroDocumento = doc;
          _clienteExistente = false;
        }
        _docCtrl.text = _titular.numeroDocumento;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _buscandoDocumento = false;
        _errorCliente = true;
        _error = 'Error al buscar: $e';
      });
    }
  }

  /// Limpia el cliente cargado y vuelve al paso de búsqueda por documento.
  void _limpiarCliente() {
    setState(() {
      _clienteListo = false;
      _clienteExistente = false;
      _titular = HuespedDraft();
      _tipoDoc = DocumentoTipo.cedula;
      _docCtrl.clear();
      _errorCliente = false;
      _error = '';
      _formVersion++;
    });
    _docFocus.requestFocus();
  }

  Future<void> _agregarAcompanante() async {
    if (!_puedeAgregar) return;
    final d = await showAcompananteDialog(context, repo: widget.repo);
    if (d != null) setState(() => _acompanantes.add(d));
  }

  Future<void> _editarAcompanante(int i) async {
    final d = await showAcompananteDialog(
      context,
      repo: widget.repo,
      inicial: _acompanantes[i],
    );
    if (d != null) setState(() => _acompanantes[i] = d);
  }

  Future<void> _agregarVehiculo() async {
    final v = await showVehiculoDialog(context);
    if (v != null) setState(() => _vehiculos.add(v));
  }

  Future<void> _editarVehiculo(int i) async {
    final v = await showVehiculoDialog(context, inicial: _vehiculos[i]);
    if (v != null) setState(() => _vehiculos[i] = v);
  }

  void _syncSalidaDesdeNoches() {
    if (_modalidad == ModalidadEstancia.horas) return;
    final calculo = _calculoSalida;
    if (calculo.esMadrugada) {
      _noches = 1;
      _salida = calculo.salidaBase;
      return;
    }
    final noches = _noches < 1 ? 1 : _noches;
    _noches = noches;
    _salida = anclarSalidaMediodia(
      diaDe(_ingreso).add(Duration(days: noches)),
    );
    if (calculo.permiteAnticipada && !_entradaAnticipada) {
      _salida = calculo.salidaBase;
    }
  }

  void _syncNochesDesdeSalida() {
    if (_modalidad == ModalidadEstancia.horas) return;
    if (_calculoSalida.esMadrugada) {
      _syncSalidaDesdeNoches();
      return;
    }
    final diff = diaDe(_salida).difference(diaDe(_ingreso)).inDays;
    _noches = diff < 1 ? 1 : diff;
    _salida = anclarSalidaMediodia(_salida);
  }

  void _aplicarIngreso(DateTime ingreso) {
    _ingreso = ingreso;
    _entradaAnticipada = true;
    _excepcionAnticipada = false;
    if (_calculoSalida.esMadrugada) _noches = 1;
    _syncSalidaDesdeNoches();
  }

  Future<HostelHuesped> _guardar(HuespedDraft d) => widget.repo.saveHuesped(
        id: d.huespedId,
        nombre: d.nombre,
        apellido: d.apellido,
        tipoDocumento: d.tipoDocumento,
        numeroDocumento: d.numeroDocumento,
        fechaNacimiento: d.fechaNacimiento,
        estadoCivil: d.estadoCivil,
        nacionalidad: d.nacionalidad,
        profesion: d.profesion,
        procedencia: d.procedencia,
        destino: d.destino,
        telefono: d.telefono,
        correo: d.correo,
        notas: d.notas,
      );

  /// Valida el paso 1 (clientes, acompañantes y habitación).
  bool _validarDatos() {
    setState(() {
      _error = '';
      _errorCliente = false;
    });
    if (_usarBuscadorDocumento && !_clienteListo) {
      setState(
          () => _error = 'Busque o registre al cliente antes de continuar.');
      _docFocus.requestFocus();
      return false;
    }
    // El documento se captura en el buscador: sincronizarlo con el titular.
    if (_usarBuscadorDocumento) {
      _titular.numeroDocumento = _docCtrl.text.trim();
      _titular.tipoDocumento = _tipoDoc;
    }
    if (_habitacion == null) {
      setState(() => _error = 'Seleccione una habitación.');
      return false;
    }
    final errTitular = _titular.errorValidacion;
    if (errTitular != null) {
      setState(() => _error = 'Titular: $errTitular');
      return false;
    }
    for (var i = 0; i < _acompanantes.length; i++) {
      final err = _acompanantes[i].errorValidacion;
      if (err != null) {
        setState(() => _error = 'Acompañante ${i + 1}: $err');
        return false;
      }
    }
    if (_personas > _capacidad) {
      setState(() =>
          _error = 'La habitación permite $_capacidad persona(s) como máximo.');
      return false;
    }
    return true;
  }

  /// Pasa al paso 2 cargando los métodos de pago y el costo vigente.
  Future<void> _siguiente() async {
    if (!_datosClienteGuardados) {
      setState(() => _error = 'Primero guarde los datos del cliente.');
      return;
    }
    if (!_validarDatos()) return;
    setState(() => _cargandoPago = true);
    try {
      final metodos = await widget.repo.cuentas.metodosPago();
      final costo = await widget.repo
          .costoPorHabitacion(_habitacion!.id, modalidad: _modalidad);
      final costoAnticipada =
          await widget.repo.costoAnticipadoPorHabitacion(_habitacion!.id);
      final tasa = await widget.repo.cuentas.tasaCambio();
      final tasaFecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      final anteriores = _titular.huespedId == null
          ? <CuentaItem>[]
          : await widget.repo.cuentas.pendientesPorHuesped(
              _titular.huespedId!,
              excluirReservaId: widget.reservaExistente?.id,
            );
      var infoPago = _infoPagoReserva;
      if (widget.modo == CheckinModo.checkinDesdeReserva &&
          widget.reservaExistente != null) {
        try {
          infoPago = await widget.repo.cuentas
              .infoPagoReserva(widget.reservaExistente!.id);
        } catch (_) {
          // Conserva la lectura previa si falla la recarga.
        }
      }
      if (!mounted) return;
      setState(() {
        _metodosPago = metodos.where((m) => m.activo).toList();
        if (_metodosPago.isEmpty) {
          _metodosPago = const [MetodoPago.efectivoPorDefecto];
        }
        _tasaCambio = tasa;
        _tasaActualizadaEn = tasaFecha;
        _lineas = const [];
        _costoHabitacion = costo;
        _costoAnticipada = costoAnticipada;
        _pendientesAnteriores = anteriores;
        _infoPagoReserva = infoPago;
        // El saldo a favor se aplica por defecto solo si queda algo por pagar.
        _usarSaldoFavor =
            anteriores.any((c) => c.esFavor) && _montoBase > 0.005;
        _deudasAnterioresSeleccionadas.clear();
        _cargandoPago = false;
        _paso = 2;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoPago = false;
        _error = 'No se pudo preparar el cobro: $e';
      });
    }
  }

  /// Guarda los datos del cliente (paso 1) y habilita Siguiente/Finalizar.
  Future<void> _guardarDatosCliente() async {
    if (!_validarDatos()) return;
    setState(() => _guardando = true);
    try {
      final titular = await _guardar(_titular);
      if (!mounted) return;
      setState(() {
        _titular.huespedId = titular.id;
        _datosClienteGuardados = true;
        _guardando = false;
        _error = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Datos del cliente guardados.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudieron guardar los datos: $e';
      });
    }
  }

  /// Finaliza el check-in. En el paso 1 no hay pago y queda pendiente por
  /// cancelar; en el paso 2 se envía el cobro para calcular deuda/saldo.
  Future<void> _finalizar() async {
    if (!_datosClienteGuardados) {
      setState(() => _error = 'Primero guarde los datos del cliente.');
      return;
    }
    if (_paso == 2 && _montoBase <= 0.005 && _totalLineas > 0.005) {
      setState(() {
        _error = 'La reserva ya está pagada y no hay saldo pendiente por '
            'cobrar. Quite las líneas de cobro adicionales para finalizar sin '
            'duplicar el pago (o seleccione deudas anteriores).';
      });
      return;
    }
    PagoCheckin? pago;
    // En el paso 2 solo se registra el cobro si hay líneas o saldo a favor.
    // Sin ninguno de los dos, "Finalizar" deja la cuenta pendiente.
    if (_paso == 2 && (_totalLineas > 0.005 || _creditoFavor > 0.005)) {
      pago = PagoCheckin(
        metodo: _lineas.isNotEmpty ? _lineas.first.metodo : MetodoPago.efectivo,
        montoRecibido: _totalLineas,
        usarSaldoFavor: _usarSaldoFavor,
        pagarDeudasAnteriores: _deudasAnterioresSeleccionadas.isNotEmpty,
        cuentaIds: _deudasAnterioresSeleccionadas.toList(),
        lineas: _lineas,
        vuelto: _vueltoApliclicable ? _vuelto : null,
      );
    }
    await _confirmar(pago: pago);
  }

  /// Abre el diálogo de tasa y la guarda en la configuración local.
  Future<void> _editarTasa() async {
    final nueva = await showTasaCambioDialog(
      context,
      inicial: _tasaCambio,
      actualizadaEn: _tasaActualizadaEn,
    );
    if (nueva == null || nueva <= 0 || !mounted) return;
    try {
      await widget.repo.cuentas.guardarTasaCambio(nueva);
      final fecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      if (!mounted) return;
      setState(() {
        _tasaCambio = nueva;
        _tasaActualizadaEn = fecha;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo guardar la tasa: $e');
    }
  }

  /// Confirma "Nueva reserva" incluyendo el anticipo si marcó "Dejar reserva
  /// paga". El cobro se guarda junto con la reserva en una sola transacción.
  Future<void> _confirmarReserva() async {
    PagoCheckin? pago;
    if (_anticipoReserva.activo) {
      pago = _anticipoReserva.construirPago(
        notaOrigen: notaOrigenAnticipoReserva,
      );
      if (pago == null) {
        setState(() {
          _error = 'Para dejar la reserva paga agregue un cobro (o use saldo a '
              'favor), o desmarque la opción "Dejar reserva paga".';
        });
        return;
      }
    }
    await _confirmar(pago: pago);
  }

  Future<void> _confirmar({PagoCheckin? pago}) async {
    if (!_validarDatos()) return;
    setState(() => _guardando = true);
    try {
      final titular = await _guardar(_titular);
      final acompanantes = <HostelHuesped>[];
      for (final d in _acompanantes) {
        acompanantes.add(await _guardar(d));
      }
      final r = widget.reservaExistente;
      final esHoras = _modalidad == ModalidadEstancia.horas;
      final HostelReserva reserva;
      if (widget.modo == CheckinModo.checkinDesdeReserva && r != null) {
        reserva = await widget.repo.realizarCheckInCompleto(
          reservaId: r.id,
          titular: titular,
          acompanantes: acompanantes,
          vehiculos: _vehiculos,
          capacidadMax: _capacidad,
          modalidad: _modalidad,
          bloqueHoras: esHoras ? _bloqueHoras : null,
          noches: _noches,
          // La misma observación capturada en el formulario pasa a la
          // estancia para que se vea en el modal de habitación ocupada.
          notas: _titular.notas,
          pago: pago,
          grupoId: _grupoId,
          fechaIngreso: _ingreso,
          fechaSalida: _salida,
          entradaAnticipada: _entradaAnticipada,
          excepcionAnticipada: _excepcionAnticipada,
          colchonAdicional: _colchonAdicional,
        );
      } else {
        reserva = await widget.repo.crearEstancia(
          habitacionId: _habitacion!.id,
          fechaIngreso: _ingreso,
          fechaSalida: esHoras ? _ingreso : _salida,
          titular: titular,
          acompanantes: acompanantes,
          vehiculos: _vehiculos,
          capacidadMax: _capacidad,
          ocupar: _ocupaAhora,
          modalidad: _modalidad,
          bloqueHoras: esHoras ? _bloqueHoras : null,
          noches: _noches,
          notas: _titular.notas,
          pago: pago,
          grupoId: _grupoId,
          entradaAnticipada: _entradaAnticipada,
          excepcionAnticipada: _excepcionAnticipada,
          colchonAdicional: _colchonAdicional,
        );
        // Aviso de reserva nueva al grupo de Hostelería por WhatsApp:
        // solo para reservas de mañana en adelante; si la entrada es hoy
        // no se avisa (para el mismo día ya está el aviso de check-in).
        if (widget.modo == CheckinModo.reserva &&
            esReservaFuturaParaWhatsapp(reserva)) {
          widget.onReservaCreada?.call(reserva);
        }
      }
      // Avisos al grupo de habitaciones vendidas (WhatsApp): el check-in
      // siempre se avisa (con o sin cobro); la reservación solo cuando nace
      // pagada con anticipo.
      if (widget.modo == CheckinModo.reserva) {
        if (pago != null && pago.tienePago) {
          widget.onReservaPagadaCreada?.call(reserva, await _datosVenta());
        }
      } else {
        final datosVenta = await _datosVenta();
        // Si el check-in se cubre solo con el anticipo ya avisado de la
        // reserva no se reenvía "cancelado con anticipo de reserva" al grupo.
        if (!esCheckinCubiertoSoloPorAnticipo(datosVenta)) {
          widget.onCheckinRealizado?.call(reserva, datosVenta);
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'Error al guardar: $e';
      });
    }
  }

  /// El vuelto solo aplica cuando hubo cobro en divisas con exceso; si las
  /// líneas cambian y el exceso desaparece, se descarta lo registrado.
  bool get _vueltoApliclicable =>
      _esCheckin &&
      _totalLineas > _totalAPagar + 0.005 &&
      _lineas.any((l) => l.metodo == MetodoPago.efectivo);

  /// Datos del aviso de habitación vendida con el estado actual del cobro.
  /// Si la tarifa aún no se cargó (check-in finalizado en el paso 1), se lee
  /// del repositorio para que el aviso no salga con costo 0.
  Future<VentaHabitacionDatos> _datosVenta() async {
    var base = _baseHabitacion;
    if (base <= 0.005 && _habitacion != null) {
      try {
        final costo = await widget.repo.costoPorHabitacion(
          _habitacion!.id,
          modalidad: _modalidad,
        );
        base = _modalidad == ModalidadEstancia.horas
            ? costo
            : costo * (_noches < 1 ? 1 : _noches);
      } catch (_) {
        // Sin tarifa legible se conserva la que hubiera.
      }
    }
    // Saldo a favor generado por este cobro: recibido - costo total - vuelto.
    final totalRecibido = _totalLineas + _creditoFavor;
    final costoTotal = base + _colchonMonto + _cargoAnticipada + _deudaAnterior;
    final vueltoUsd = _vuelto?.divisasUsd ?? 0;
    final saldoAFavorGenerado = totalRecibido - costoTotal - vueltoUsd;

    return VentaHabitacionDatos(
      habitacionNumero: _habitacion?.numero,
      tipoHabitacion: _habitacion?.tipo ?? '',
      titularNombre: '${_titular.nombre} ${_titular.apellido}'.trim(),
      esOp: _modalidad == ModalidadEstancia.horas,
      costoHabitacion: base,
      entradaAnticipada: _cargoAnticipada,
      colchonAdicional: _colchonMonto,
      anticipoAplicado: _yaPagadoAplicado,
      lineas: _lineas,
      saldoAFavorUsado: _creditoFavor,
      saldoAFavorGenerado: saldoAFavorGenerado > 0 ? saldoAFavorGenerado : 0,
      vuelto: _vueltoApliclicable ? _vuelto : null,
    );
  }

  Future<void> _nuevoGrupo() async {
    setState(() => _cargandoGrupos = true);
    try {
      final grupo = await showGrupoFormDialog(
        context,
        repo: widget.repo,
      );
      if (grupo == null || !mounted) {
        if (mounted) setState(() => _cargandoGrupos = false);
        return;
      }
      final grupos = await widget.repo.getGrupos();
      if (!mounted) return;
      setState(() {
        _grupos = grupos;
        _grupoId = grupo.id;
        _cargandoGrupos = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoGrupos = false;
        _error = 'No se pudo crear el grupo: $e';
      });
    }
  }

  String get _titulo => switch (widget.modo) {
        CheckinModo.reserva => 'Nueva reserva',
        CheckinModo.checkinDirecto => 'Check-in directo',
        CheckinModo.checkinDesdeReserva => 'Check-in',
      };

  String get _accion => switch (widget.modo) {
        CheckinModo.reserva => 'Reservar',
        _ => 'Registrar check-in',
      };

  @override
  Widget build(BuildContext context) {
    final usarBuscador = _usarBuscadorDocumento;
    final mostrarFormulario = !usarBuscador || _clienteListo;
    final titulo = _esCheckin ? '$_titulo · Paso $_paso de 2' : _titulo;
    final bloqueado = _guardando ||
        !_cargado ||
        (usarBuscador && !_clienteListo) ||
        _cargandoPago;

    return AlertDialog(
      title: Text(titulo),
      content: SizedBox(
        width: 1040,
        child: !_cargado
            ? const SizedBox(
                height: 120, child: Center(child: CircularProgressIndicator()))
            : _paso == 2 && _esCheckin
                ? CheckinPagoPaso(
                    habitacion: _habitacion,
                    modalidad: _modalidad,
                    noches: _noches,
                    costoEstanciaActual: _costoEstanciaActual,
                    montoBase: _montoBase,
                    totalAPagar: _totalAPagar,
                    metodosPago: _metodosPago,
                    creditoFavor: _creditoFavor,
                    tasaCambio: _tasaCambio,
                    tasaActualizadaEn: _tasaActualizadaEn,
                    error: _error,
                    pendientesAnteriores: _pendientesAnteriores,
                    deudasSeleccionadas: _deudasAnterioresSeleccionadas,
                    usarSaldoFavor: _usarSaldoFavor,
                    deudaAnteriorSeleccionada: _deudaAnterior,
                    favorAnterior: _favorAnterior,
                    lineas: _lineas,
                    onLineasChanged: (lineas) =>
                        setState(() => _lineas = lineas),
                    onEditarTasa: _editarTasa,
                    onToggleDeuda: (id, v) => setState(() {
                      if (v ?? false) {
                        _deudasAnterioresSeleccionadas.add(id);
                      } else {
                        _deudasAnterioresSeleccionadas.remove(id);
                      }
                    }),
                    onUsarSaldoFavorChanged: (v) =>
                        setState(() => _usarSaldoFavor = v),
                    yaPagadoEstancia: _yaPagadoAplicado,
                    cargoColchon: _colchonMonto,
                    vuelto: _vuelto,
                    onVueltoChanged: (v) => setState(() => _vuelto = v),
                  )
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (usarBuscador) ...[
                          if (_habitacion != null)
                            ResumenHabitacionFila(habitacion: _habitacion!),
                          const SizedBox(height: 12),
                          ClienteIdentificacionSeccion(
                            tipoDoc: _tipoDoc,
                            docCtrl: _docCtrl,
                            docFocus: _docFocus,
                            buscando: _buscandoDocumento,
                            guardando: _guardando,
                            clienteListo: _clienteListo,
                            clienteExistente: _clienteExistente,
                            titularEtiqueta: _titular.etiqueta,
                            formVersion: _formVersion,
                            error: _errorCliente ? _error : '',
                            onTipoDocChanged: (v) => setState(() {
                              _tipoDoc = v;
                              _titular.tipoDocumento = v;
                            }),
                            onDocChanged: (v) {
                              _titular.numeroDocumento = v;
                              _titular.tipoDocumento = _tipoDoc;
                            },
                            onBuscar: _buscarHuespedPorDocumento,
                            onLimpiar: _limpiarCliente,
                          ),
                        ],
                        if (mostrarFormulario) ...[
                          const SizedBox(height: 16),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: CheckinPanelSeccion(
                                  children: [
                                    const SeccionTitulo(
                                        titulo: 'Datos del titular'),
                                    const SizedBox(height: 8),
                                    HuespedForm(
                                      key: ValueKey(_formVersion),
                                      draft: _titular,
                                      mostrarDocumento: !usarBuscador,
                                      autofocus:
                                          usarBuscador && !_clienteExistente,
                                      onChanged: () => setState(() {}),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: CheckinPanelSeccion(
                                  children: [
                                    AcompanantesSeccion(
                                      acompanantes: _acompanantes,
                                      personas: _personas,
                                      capacidad: _capacidad,
                                      guardando: _guardando,
                                      onAgregar: _agregarAcompanante,
                                      onEditar: _editarAcompanante,
                                      onEliminar: (i) => setState(
                                          () => _acompanantes.removeAt(i)),
                                    ),
                                    const SizedBox(height: 16),
                                    VehiculosSeccion(
                                      vehiculos: _vehiculos,
                                      guardando: _guardando,
                                      onAgregar: _agregarVehiculo,
                                      onEditar: _editarVehiculo,
                                      onEliminar: (i) => setState(
                                          () => _vehiculos.removeAt(i)),
                                    ),
                                    const SizedBox(height: 12),
                                    SizedBox(
                                      width: double.infinity,
                                      child: Material(
                                        color: Colors.transparent,
                                        child: Row(
                                          children: [
                                            Checkbox(
                                              value: _colchonAdicional,
                                              onChanged: (v) => setState(() =>
                                                  _colchonAdicional =
                                                      v ?? false),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const Text(
                                                    'Colchón adicional',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    '+ ${formatoMoneda(costoColchonAdicional)}',
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: Colors.grey,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: CheckinPanelSeccion(
                                  children: [
                                    EstadiaSeccion(
                                      habitaciones: widget.habitaciones,
                                      habitacion: _habitacion,
                                      habitacionFija: widget.habitacionFija ??
                                          widget.reservaExistente,
                                      grupos: _grupos,
                                      grupoId: _grupoId,
                                      cargandoGrupos: _cargandoGrupos,
                                      guardando: _guardando,
                                      ingreso: _ingreso,
                                      salida: _salida,
                                      modalidad: _modalidad,
                                      bloqueHoras: _bloqueHoras,
                                      noches: _noches,
                                      onHabitacionChanged: (id) {
                                        setState(() => _habitacion = widget
                                            .habitaciones
                                            .firstWhere((h) => h.id == id));
                                        _cargarCostoEstancia();
                                      },
                                      onGrupoChanged: (id) =>
                                          setState(() => _grupoId = id),
                                      onNuevoGrupo: _nuevoGrupo,
                                      onModalidadChanged: (m) {
                                        setState(() {
                                          _modalidad = m;
                                          if (m == ModalidadEstancia.noche) {
                                            _syncSalidaDesdeNoches();
                                          }
                                        });
                                        _cargarCostoEstancia();
                                      },
                                      onIngresoChanged: (d) => setState(() {
                                        _aplicarIngreso(d);
                                      }),
                                      onSalidaChanged: (d) => setState(() {
                                        _salida = d;
                                        _syncNochesDesdeSalida();
                                      }),
                                      onNochesChanged: (n) => setState(() {
                                        _noches = n;
                                        _syncSalidaDesdeNoches();
                                      }),
                                      onBloqueChanged: (v) =>
                                          setState(() => _bloqueHoras = v),
                                    ),
                                    const SizedBox(height: 12),
                                    EntradaAnticipadaSeccion(
                                      visible: _permiteAnticipada,
                                      entradaAnticipada: _entradaAnticipada,
                                      excepcionAnticipada: _excepcionAnticipada,
                                      costoAnticipada: _costoAnticipada,
                                      salida: _salida,
                                      guardando: _guardando,
                                      onAceptarChanged: (v) => setState(() {
                                        _entradaAnticipada = v;
                                        _excepcionAnticipada = false;
                                        _syncSalidaDesdeNoches();
                                      }),
                                      onExcepcionChanged: (v) => setState(() {
                                        _excepcionAnticipada = v;
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          // Estado de pago de la reserva al ingresar desde
                          // una reserva existente (con o sin anticipo).
                          if (widget.modo == CheckinModo.checkinDesdeReserva &&
                              _infoPagoReserva != null &&
                              (_infoPagoReserva!.tieneAbono ||
                                  _infoPagoReserva!.pagada)) ...[
                            const SizedBox(height: 12),
                            _BannerPagoReserva(
                              info: _infoPagoReserva!,
                              pendienteActual: _pendienteHabitacion,
                            ),
                          ],
                          // Opción "Dejar reserva paga" al crear la reserva.
                          if (widget.modo == CheckinModo.reserva) ...[
                            const SizedBox(height: 12),
                            ReservaPagoAnticipadoSeccion(
                              repo: widget.repo,
                              total: _costoHabitacionConColchon,
                              titularId: _titular.huespedId,
                              onChanged: (sel) => setState(() {
                                _anticipoReserva = sel;
                              }),
                            ),
                          ],
                          if (_error.isNotEmpty && !_errorCliente) ...[
                            const SizedBox(height: 12),
                            SelectableText(_error,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error)),
                          ],
                        ] else ...[
                          const SizedBox(height: 16),
                          const PistaDocumento(),
                        ],
                      ],
                    ),
                  ),
      ),
      actions: [
        // En check-in, paso 1: antes de guardar solo "Cancelar" y "Guardar".
        // Después de guardar se muestran "Siguiente" (cobrar) y "Finalizar"
        // (dejar la cuenta pendiente).
        if (!_esCheckin) ...[
          TextButton(
            onPressed: _guardando ? null : () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: bloqueado ? null : _confirmarReserva,
            child: Text(_guardando ? 'Guardando…' : _accion),
          ),
        ] else if (_paso == 1 && !_datosClienteGuardados) ...[
          TextButton(
            onPressed: _guardando ? null : () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: bloqueado ? null : _guardarDatosCliente,
            child: Text(_guardando ? 'Guardando…' : 'Guardar'),
          ),
        ] else if (_paso == 1) ...[
          TextButton(
            onPressed: bloqueado ? null : _finalizar,
            child: Text(_guardando ? 'Guardando…' : 'Finalizar'),
          ),
          FilledButton(
            onPressed: bloqueado ? null : _siguiente,
            child: const Text('Siguiente'),
          ),
        ] else ...[
          TextButton(
            onPressed: bloqueado ? null : () => setState(() => _paso = 1),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: bloqueado ? null : _finalizar,
            child: Text(_guardando ? 'Guardando…' : 'Finalizar'),
          ),
        ],
      ],
    );
  }
}

/// Aviso en el paso 1 de check-in desde reserva con el estado de anticipos.
class _BannerPagoReserva extends StatelessWidget {
  const _BannerPagoReserva({
    required this.info,
    required this.pendienteActual,
  });

  final ReservaPagoInfo info;
  final double pendienteActual;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final saldada = info.pagada && pendienteActual <= 0.005;
    final color = saldada ? Colors.green.shade700 : scheme.primary;
    final fondo = saldada
        ? Colors.green.withValues(alpha: 0.10)
        : scheme.primaryContainer.withValues(alpha: 0.45);

    final String titulo;
    final String detalle;
    if (saldada) {
      titulo = 'Reserva paga';
      detalle = 'El cliente ya pagó ${formatoMoneda(info.pagado)} de la '
          'habitación. Al ingresar no se vuelve a cobrar.';
    } else if (info.pagada && pendienteActual > 0.005) {
      titulo = 'Reserva pagada · Hay diferencia por ajustes';
      detalle = 'Abonó ${formatoMoneda(info.pagado)}. Por los cambios de '
          'estancia queda por cobrar ${formatoMoneda(pendienteActual)} de '
          'habitación.';
    } else {
      titulo = 'Abono en reserva: ${formatoMoneda(info.pagado)}';
      detalle = pendienteActual > 0.005
          ? 'Falta ${formatoMoneda(pendienteActual)} de habitación. Al '
              'ingresar solo se cobra la diferencia.'
          : 'El monto abonado cubre la habitación.';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            saldada ? Icons.check_circle : Icons.payments_outlined,
            color: color,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detalle,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
