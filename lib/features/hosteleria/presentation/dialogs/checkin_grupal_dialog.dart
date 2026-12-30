import 'package:flutter/material.dart';

import '../../../../core/models/habitacion_models.dart';
import '../../../../core/models/hosteleria_models.dart';
import '../../../../core/utils/formato_moneda.dart';
import '../../data/hostel_estancia_calculos.dart';
import '../../data/hosteleria_repository.dart';
import '../../data/metodo_pago_models.dart';
import '../forms/huesped_draft.dart';
import '../widgets/checkin_acompanantes_seccion.dart';
import '../widgets/checkin_seccion_ui.dart';
import '../widgets/huesped_form.dart';
import '../widgets/pago_lineas_lista.dart';
import '../widgets/pago_multi_form.dart';
import '../widgets/pago_resumen_totales.dart';
import 'acompanante_dialog.dart';
import 'grupo_form_dialog.dart';
import 'tasa_cambio_dialog.dart';

/// Estado mutable de una habitación dentro del check-in grupal.
class _RoomState {
  _RoomState(this.habitacion, this.reserva);

  final Habitacion habitacion;
  final HostelReserva? reserva;
  final TextEditingController docCtrl = TextEditingController();

  HuespedDraft titular = HuespedDraft();
  final List<HuespedDraft> acompanantes = [];
  bool colchon = false;

  /// `true` cuando el cliente ya fue identificado (buscado o precargado).
  bool clienteListo = false;
  bool buscando = false;
  String tipoDoc = DocumentoTipo.cedula;
  String? error;

  /// Fuerza el rebuild del [HuespedForm] al reemplazar el draft.
  int formVersion = 0;

  void dispose() {
    docCtrl.dispose();
  }
}

/// Diálogo orquestador de check-in grupal en 3 pasos:
///
/// 1. **Grupo y estadía**: selección/creación del grupo, fechas, modalidad,
///    noches y entrada anticipada (comunes a todas las habitaciones).
/// 2. **Huéspedes por habitación**: búsqueda por documento o formulario
///    completo del titular, acompañantes y colchón adicional por habitación.
/// 3. **Pago grupal**: resumen de costos por habitación, líneas de cobro
///    multi-método y cobro único de todas las deudas pendientes del grupo.
///
/// Retorna `true` si se registraron todos los check-ins.
class CheckinGrupalDialog extends StatefulWidget {
  const CheckinGrupalDialog({
    super.key,
    required this.repo,
    required this.habitaciones,
    required this.reservasPorHabitacion,
  });

  final HosteleriaRepository repo;
  final List<Habitacion> habitaciones;
  final Map<int, HostelReserva> reservasPorHabitacion;

  @override
  State<CheckinGrupalDialog> createState() => _CheckinGrupalDialogState();
}

class _CheckinGrupalDialogState extends State<CheckinGrupalDialog> {
  late final List<_RoomState> _rooms;

  int _paso = 1;
  bool _cargado = false;
  bool _guardando = false;
  String _error = '';

  /// Grupo al que se asignan todas las estancias (requerido).
  int? _grupoId;
  List<HostelGrupo> _grupos = const [];
  bool _cargandoGrupos = false;

  // Estadía común.
  late DateTime _ingreso;
  late DateTime _salida;
  ModalidadEstancia _modalidad = ModalidadEstancia.noche;
  int _bloqueHoras = 3;
  int _noches = 1;
  bool _entradaAnticipada = true;
  bool _excepcionAnticipada = false;

  // Costos por habitación (se cargan al pasar al paso 3).
  final Map<int, double> _costos = {};
  final Map<int, double> _costosAnticipada = {};

  /// Saldos de estancias anteriores que el check-in trasladará a las
  /// estancias del grupo (`_trasladarPendientes`). Se suman al total del
  /// paso 3 para que el cobro cubra las deudas reales.
  double _deudaPreviaGrupo = 0;

  // Pago grupal.
  List<MetodoPago> _metodosPago = const [MetodoPago.efectivoPorDefecto];
  List<LineaPago> _lineas = const [];
  double _tasaCambio = 0;
  String _tasaActualizadaEn = '';

  CalculoSalidaEstancia get _calculoSalida => calcularSalidaEstancia(_ingreso);

  bool get _permiteAnticipada =>
      _modalidad == ModalidadEstancia.noche && _calculoSalida.permiteAnticipada;

  double get _totalLineas =>
      _lineas.fold<double>(0, (sum, linea) => sum + linea.montoUsd);

  HostelGrupo? get _grupoSel =>
      _grupos.where((g) => g.id == _grupoId).firstOrNull;

  /// Costo estimado de una habitación (base + colchón + anticipada).
  double _costoHabitacion(int habId) {
    final base = _modalidad == ModalidadEstancia.noche
        ? (_costos[habId] ?? 0) * (_noches < 1 ? 1 : _noches)
        : (_costos[habId] ?? 0);
    final room = _rooms.firstWhere((r) => r.habitacion.id == habId);
    final colchon = room.colchon ? costoColchonAdicional : 0.0;
    final anticipada = _permiteAnticipada &&
            _entradaAnticipada &&
            !_excepcionAnticipada
        ? (_costosAnticipada[habId] ?? 0)
        : 0.0;
    return base + colchon + anticipada;
  }

  double get _totalGrupal => _rooms.fold<double>(
          0, (sum, r) => sum + _costoHabitacion(r.habitacion.id)) +
      _deudaPreviaGrupo;

  @override
  void initState() {
    super.initState();
    _ingreso = DateTime.now();
    _salida = _calculoSalida.salida;
    _rooms = [
      for (final h in widget.habitaciones)
        _RoomState(h, widget.reservasPorHabitacion[h.id]),
    ];
    _init();
  }

  @override
  void dispose() {
    for (final r in _rooms) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    // Precarga de huéspedes y acompañantes de reservas existentes.
    for (final room in _rooms) {
      final r = room.reserva;
      if (r == null) continue;
      try {
        final huesped = await widget.repo.getHuespedById(r.huespedId);
        if (huesped != null) {
          room.titular = HuespedDraft.desde(huesped);
          room.docCtrl.text = huesped.documento ?? '';
          room.tipoDoc = huesped.tipoDocumento ?? DocumentoTipo.cedula;
          room.clienteListo = true;
          room.formVersion++;
        }
        final personas = await widget.repo.getPersonasDeReserva(r.id);
        for (final p in personas) {
          if (p.rol == 'titular') continue;
          final h = p.huesped;
          if (h != null) room.acompanantes.add(HuespedDraft.desde(h));
        }
      } catch (_) {
        // Si no se pueden precargar, se llena manualmente en el paso 2.
      }
    }
    _cargarGrupos();
    if (!mounted) return;
    setState(() => _cargado = true);
  }

  Future<void> _cargarGrupos() async {
    setState(() => _cargandoGrupos = true);
    try {
      final grupos = await widget.repo.getGrupos();
      if (!mounted) return;
      setState(() {
        _grupos = grupos;
        _cargandoGrupos = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _grupos = const [];
        _cargandoGrupos = false;
      });
    }
  }

  Future<void> _nuevoGrupo() async {
    setState(() => _cargandoGrupos = true);
    try {
      final grupo = await showGrupoFormDialog(context, repo: widget.repo);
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

  Future<void> _buscarHuesped(_RoomState room) async {
    final doc = room.docCtrl.text.trim();
    if (doc.isEmpty) {
      setState(() => room.error = 'Escriba el número de documento.');
      return;
    }
    setState(() {
      room.buscando = true;
      room.error = null;
    });
    try {
      final huesped = await widget.repo.buscarHuespedPorDocumento(doc);
      if (!mounted) return;
      setState(() {
        room.buscando = false;
        room.clienteListo = true;
        room.formVersion++;
        if (huesped != null) {
          room.titular = HuespedDraft.desde(huesped);
          room.tipoDoc = huesped.tipoDocumento ?? DocumentoTipo.cedula;
        } else {
          room.titular = HuespedDraft()
            ..tipoDocumento = room.tipoDoc
            ..numeroDocumento = doc;
        }
        room.docCtrl.text = room.titular.numeroDocumento;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        room.buscando = false;
        room.error = 'Error al buscar: $e';
      });
    }
  }

  void _limpiarCliente(_RoomState room) {
    setState(() {
      room.clienteListo = false;
      room.titular = HuespedDraft();
      room.tipoDoc = DocumentoTipo.cedula;
      room.docCtrl.clear();
      room.error = null;
      room.formVersion++;
    });
  }

  Future<void> _agregarAcompanante(_RoomState room) async {
    final capacidad = room.habitacion.maxPersonas;
    if (1 + room.acompanantes.length >= capacidad) return;
    final d = await showAcompananteDialog(context, repo: widget.repo);
    if (d != null) setState(() => room.acompanantes.add(d));
  }

  Future<void> _editarAcompanante(_RoomState room, int i) async {
    final d = await showAcompananteDialog(
      context,
      repo: widget.repo,
      inicial: room.acompanantes[i],
    );
    if (d != null) setState(() => room.acompanantes[i] = d);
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

  void _aplicarIngreso(DateTime fecha) {
    // showDatePicker devuelve medianoche. Si se usara tal cual, toda llegada
    // caería en la franja de madrugada (00:00-05:59) y la regla del
    // repositorio descartaría la fecha de salida seleccionada (fuerza las
    // 12:00 del mismo día). Se conserva la hora real del día para que la
    // regla evalúe la hora efectiva de la llegada.
    final anterior = _ingreso;
    _ingreso = DateTime(
      fecha.year,
      fecha.month,
      fecha.day,
      anterior.hour,
      anterior.minute,
      anterior.second,
    );
    _entradaAnticipada = true;
    _excepcionAnticipada = false;
    if (_calculoSalida.esMadrugada) _noches = 1;
    _syncSalidaDesdeNoches();
  }

  /// Valida el paso 1: grupo obligatorio.
  String? _validarPaso1() {
    if (_grupoId == null) return 'Seleccione o cree un grupo para continuar.';
    return null;
  }

  /// Valida el paso 2: cada habitación necesita titular válido.
  String? _validarPaso2() {
    for (final room in _rooms) {
      if (!room.clienteListo) {
        return 'Habitación ${room.habitacion.numero}: busque o registre al cliente.';
      }
      final err = room.titular.errorValidacion;
      if (err != null) {
        return 'Habitación ${room.habitacion.numero} — Titular: $err';
      }
      for (var i = 0; i < room.acompanantes.length; i++) {
        final errA = room.acompanantes[i].errorValidacion;
        if (errA != null) {
          return 'Habitación ${room.habitacion.numero} — '
              'Acompañante ${i + 1}: $errA';
        }
      }
      final capacidad = room.habitacion.maxPersonas;
      if (1 + room.acompanantes.length > capacidad) {
        return 'Habitación ${room.habitacion.numero}: la capacidad máxima es '
            '$capacidad persona(s).';
      }
    }
    return null;
  }

  /// Pasa al paso 3 cargando costos, métodos de pago y tasa.
  Future<void> _irAlPago() async {
    final err = _validarPaso1();
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final err2 = _validarPaso2();
    if (err2 != null) {
      setState(() => _error = err2);
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      final metodos = await widget.repo.cuentas.metodosPago();
      final tasa = await widget.repo.cuentas.tasaCambio();
      final tasaFecha = await widget.repo.cuentas.tasaCambioActualizadaEn();
      for (final room in _rooms) {
        final costo = await widget.repo
            .costoPorHabitacion(room.habitacion.id, modalidad: _modalidad);
        final costoAnt =
            await widget.repo.costoAnticipadoPorHabitacion(room.habitacion.id);
        _costos[room.habitacion.id] = costo;
        _costosAnticipada[room.habitacion.id] = costoAnt;
      }
      // Saldos de estancias anteriores que el check-in trasladará al grupo:
      // deudas pendientes del huésped cuya reserva no es futura (las reservas
      // 'reservada' conservan su deuda y no se trasladan).
      final reservas = await widget.repo.getReservas();
      final estadoPorReserva = <int, HostelReservaEstado>{
        for (final r in reservas) r.id: r.estado,
      };
      final huespedesContados = <int>{};
      var previa = 0.0;
      for (final room in _rooms) {
        final id = room.titular.huespedId;
        if (id == null || !huespedesContados.add(id)) continue;
        final pendientes =
            await widget.repo.cuentas.pendientesPorHuesped(id);
        for (final c in pendientes) {
          if (!c.esDeuda || c.saldoPendiente <= 0.005) continue;
          final rid = c.reservaId;
          if (rid != null &&
              estadoPorReserva[rid] == HostelReservaEstado.reservada) {
            continue;
          }
          previa += c.saldoPendiente;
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
        _deudaPreviaGrupo = previa;
        _lineas = const [];
        _guardando = false;
        _paso = 3;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'No se pudo preparar el cobro: $e';
      });
    }
  }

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

  /// Registra el check-in de todas las habitaciones. Si [cobrar] es `true` y
  /// hay líneas de cobro, aplica un pago grupal único sobre las deudas
  /// pendientes del grupo.
  Future<void> _finalizar({required bool cobrar}) async {
    final err1 = _validarPaso1();
    if (err1 != null) {
      setState(() => _error = err1);
      return;
    }
    final err2 = _validarPaso2();
    if (err2 != null) {
      setState(() => _error = err2);
      return;
    }
    if (cobrar && _totalLineas <= 0.005) {
      setState(() => _error = 'Agregue al menos una línea de cobro o use '
          '"Dejar pendiente".');
      return;
    }
    setState(() {
      _guardando = true;
      _error = '';
    });
    try {
      final esHoras = _modalidad == ModalidadEstancia.horas;
      final fechaSalida = esHoras ? _ingreso : _salida;

      // 1. Guardar huéspedes y registrar el check-in de cada habitación.
      for (final room in _rooms) {
        final titular = await _guardar(room.titular);
        final acompanantes = <HostelHuesped>[];
        for (final d in room.acompanantes) {
          acompanantes.add(await _guardar(d));
        }
        final r = room.reserva;
        if (r != null) {
          await widget.repo.realizarCheckInCompleto(
            reservaId: r.id,
            titular: titular,
            acompanantes: acompanantes,
            capacidadMax: room.habitacion.maxPersonas,
            modalidad: _modalidad,
            bloqueHoras: esHoras ? _bloqueHoras : null,
            noches: _noches,
            notas: room.titular.notas,
            grupoId: _grupoId,
            fechaIngreso: _ingreso,
            fechaSalida: _salida,
            entradaAnticipada: _entradaAnticipada,
            excepcionAnticipada: _excepcionAnticipada,
            colchonAdicional: room.colchon,
          );
        } else {
          await widget.repo.crearEstancia(
            habitacionId: room.habitacion.id,
            fechaIngreso: _ingreso,
            fechaSalida: fechaSalida,
            titular: titular,
            acompanantes: acompanantes,
            capacidadMax: room.habitacion.maxPersonas,
            ocupar: true,
            modalidad: _modalidad,
            bloqueHoras: esHoras ? _bloqueHoras : null,
            noches: _noches,
            notas: room.titular.notas,
            grupoId: _grupoId,
            entradaAnticipada: _entradaAnticipada,
            excepcionAnticipada: _excepcionAnticipada,
            colchonAdicional: room.colchon,
          );
        }
      }

      // 2. Cobro grupal único sobre las deudas pendientes del grupo.
      if (cobrar && _grupoId != null) {
        final deudas =
            await widget.repo.cuentas.deudasPendientesGrupo(_grupoId!);
        final cuentaIds = deudas
            .where((c) => c.esDeuda && c.saldoPendiente > 0.005)
            .map((c) => c.id)
            .toList();
        if (cuentaIds.isEmpty) {
          throw StateError(
            'El grupo no tiene deudas pendientes que cobrar. Las estancias '
            'se registraron, pero no se aplicó ningún pago.',
          );
        }
        final pago = PagoCheckin(
          metodo: _lineas.first.metodo,
          montoRecibido: _totalLineas,
          cuentaIds: cuentaIds,
          lineas: _lineas,
        );
        await widget.repo.cuentas.registrarPagoGrupo(
          pago: pago,
          cuentaIds: cuentaIds,
          grupoId: _grupoId,
          grupoNombre: _grupoSel?.nombre,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = 'Error al guardar: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final titulo = 'Check-in grupal · Paso $_paso de 3';

    return AlertDialog(
      title: Text(titulo),
      content: SizedBox(
        width: 1040,
        child: !_cargado
            ? const SizedBox(
                height: 120, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_paso == 1) _pasoGrupoEstadia(context, scheme),
                    if (_paso == 2) _pasoHuespedes(context, scheme),
                    if (_paso == 3) _pasoPago(context, scheme),
                    if (_error.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SelectableText(
                        _error,
                        style: TextStyle(color: scheme.error),
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        if (_paso == 1)
          FilledButton(
            onPressed: _guardando
                ? null
                : () {
                    final err = _validarPaso1();
                    if (err != null) {
                      setState(() => _error = err);
                      return;
                    }
                    setState(() {
                      _paso = 2;
                      _error = '';
                    });
                  },
            child: const Text('Siguiente'),
          )
        else if (_paso == 2) ...[
          TextButton(
            onPressed: _guardando ? null : () => setState(() => _paso = 1),
            child: const Text('Atrás'),
          ),
          FilledButton(
            onPressed: _guardando ? null : _irAlPago,
            child: Text(_guardando ? 'Preparando…' : 'Siguiente'),
          ),
        ] else ...[
          TextButton(
            onPressed: _guardando ? null : () => setState(() => _paso = 2),
            child: const Text('Atrás'),
          ),
          OutlinedButton(
            onPressed: _guardando ? null : () => _finalizar(cobrar: false),
            child: Text(_guardando ? 'Guardando…' : 'Dejar pendiente'),
          ),
          FilledButton(
            onPressed: _guardando ? null : () => _finalizar(cobrar: true),
            child: Text(_guardando ? 'Guardando…' : 'Cobrar y registrar'),
          ),
        ],
      ],
    );
  }

  /// Paso 1: grupo y estadía común a todas las habitaciones.
  Widget _pasoGrupoEstadia(BuildContext context, ColorScheme scheme) {
    final esHoras = _modalidad == ModalidadEstancia.horas;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: CheckinPanelSeccion(
            children: [
              const SeccionTitulo(titulo: 'Grupo'),
              const SizedBox(height: 8),
              if (_cargandoGrupos && _grupos.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_grupos.isEmpty)
                Text(
                  'No hay grupos registrados. Cree uno para continuar.',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                )
              else
                DropdownButtonFormField<int>(
                  value: _grupoId,
                  decoration: const InputDecoration(
                    labelText: 'Grupo',
                    prefixIcon: Icon(Icons.groups_2_outlined),
                  ),
                  items: [
                    for (final g in _grupos)
                      DropdownMenuItem<int>(
                        value: g.id,
                        child: Text(g.nombre),
                      ),
                  ],
                  onChanged: (v) => setState(() => _grupoId = v),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _cargandoGrupos ? null : _nuevoGrupo,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Nuevo grupo'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${widget.habitaciones.length} habitación'
                      '${widget.habitaciones.length == 1 ? '' : 'es'} en este '
                      'check-in',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: CheckinPanelSeccion(
            children: [
              const SeccionTitulo(titulo: 'Estadía (común a todas)'),
              const SizedBox(height: 8),
              SegmentedButton<ModalidadEstancia>(
                segments: const [
                  ButtonSegment<ModalidadEstancia>(
                    value: ModalidadEstancia.noche,
                    label: Text('Noche'),
                    icon: Icon(Icons.nights_stay, size: 18),
                  ),
                  ButtonSegment<ModalidadEstancia>(
                    value: ModalidadEstancia.horas,
                    label: Text('OP (horas)'),
                    icon: Icon(Icons.timer_outlined, size: 18),
                  ),
                ],
                selected: {_modalidad},
                onSelectionChanged: (s) {
                  setState(() {
                    _modalidad = s.first;
                    if (_modalidad == ModalidadEstancia.noche) {
                      _syncSalidaDesdeNoches();
                    }
                  });
                },
              ),
              const SizedBox(height: 10),
              if (esHoras)
                DropdownButtonFormField<int>(
                  value: _bloqueHoras,
                  decoration: const InputDecoration(labelText: 'Bloque (horas)'),
                  items: [
                    for (var h = 1; h <= 12; h++)
                      DropdownMenuItem<int>(
                        value: h,
                        child: Text('$h hora${h == 1 ? '' : 's'}'),
                      ),
                  ],
                  onChanged: (v) => setState(() => _bloqueHoras = v ?? 3),
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: _FechaCampo(
                        label: 'Ingreso',
                        fecha: _ingreso,
                        onTap: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: _ingreso,
                            firstDate: DateTime.now().subtract(
                                const Duration(days: 7)),
                            lastDate: DateTime.now()
                                .add(const Duration(days: 365)),
                          );
                          if (d != null) _aplicarIngreso(d);
                        },
                      ),
                    ),
                     const SizedBox(width: 8),
                     Expanded(
                       child: _FechaCampo(
                         label: 'Salida',
                         fecha: _salida,
                         habilitado: !_calculoSalida.esMadrugada,
                         onTap: () async {
                           final d = await showDatePicker(
                             context: context,
                             initialDate: _salida,
                             firstDate: _ingreso,
                             lastDate: DateTime.now()
                                 .add(const Duration(days: 365)),
                           );
                           if (d == null) return;
                           setState(() {
                             _salida = anclarSalidaMediodia(d);
                             final diff = diaDe(_salida)
                                 .difference(diaDe(_ingreso))
                                 .inDays;
                             _noches = diff < 1 ? 1 : diff;
                           });
                         },
                       ),
                     ),
                     const SizedBox(width: 8),
                     SizedBox(
                       width: 90,
                       child: TextFormField(
                         // Se reconstruye cuando cambian las noches o la
                         // modalidad de madrugada para mostrar el valor
                         // vigente (initialValue no se actualiza solo).
                         key: ValueKey('noches-$_noches-${_modalidad == ModalidadEstancia.noche && _calculoSalida.esMadrugada}'),
                         initialValue: '$_noches',
                         enabled: !_calculoSalida.esMadrugada,
                         decoration: const InputDecoration(labelText: 'Noches'),
                         keyboardType: TextInputType.number,
                         onChanged: (v) {
                           final n = int.tryParse(v.trim());
                           if (n == null || n < 1) return;
                           setState(() {
                             _noches = n;
                             _syncSalidaDesdeNoches();
                           });
                         },
                       ),
                     ),
                   ],
                 ),
                 if (_calculoSalida.esMadrugada) ...[
                   const SizedBox(height: 8),
                   Text(
                     'Llegada de madrugada (antes de las 06:00): la salida es '
                     'a las 12:00 del mismo día por regla de la posada y se '
                     'cobra una noche, sin entrada anticipada.',
                     style: TextStyle(
                       fontSize: 11.5,
                       color: scheme.onSurfaceVariant,
                     ),
                   ),
                 ],
                const SizedBox(height: 10),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _entradaAnticipada,
                  title: const Text('Entrada anticipada (llegada 06:00-12:00)'),
                  subtitle: _permiteAnticipada
                      ? Text(
                          _excepcionAnticipada
                              ? 'Excepción: no se cobra'
                              : '+ ${formatoMoneda(_costosAnticipada.values.fold<double>(0, (a, b) => a + b))} (estimado)',
                          style: const TextStyle(fontSize: 11),
                        )
                      : null,
                  onChanged: _permiteAnticipada
                      ? (v) => setState(() {
                            _entradaAnticipada = v ?? true;
                            _excepcionAnticipada = false;
                            _syncSalidaDesdeNoches();
                          })
                      : null,
                ),
                if (_permiteAnticipada && _entradaAnticipada)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: _excepcionAnticipada,
                    title: const Text('Excepción (no cobrar anticipada)'),
                    onChanged: (v) => setState(
                        () => _excepcionAnticipada = v ?? false),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Paso 2: huéspedes por habitación.
  Widget _pasoHuespedes(BuildContext context, ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Identifique al titular de cada habitación. Puede buscar por documento '
          'o llenar el formulario completo.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        for (final room in _rooms) _tarjetaHabitacion(context, room),
      ],
    );
  }

  Widget _tarjetaHabitacion(BuildContext context, _RoomState room) {
    final scheme = Theme.of(context).colorScheme;
    final h = room.habitacion;
    final capacidad = h.maxPersonas;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: scheme.primaryContainer,
                  child: Text(
                    h.numero,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Habitación ${h.numero}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${[h.piso, h.tipo].whereType<String>().join(' · ')}'
                        ' · máx $capacidad persona(s)',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (room.clienteListo)
                  TextButton(
                    onPressed: () => _limpiarCliente(room),
                    child: const Text('Cambiar cliente'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (!room.clienteListo)
              Row(
                children: [
                  SizedBox(
                    width: 165,
                    child: DropdownButtonFormField<String>(
                      value: room.tipoDoc,
                      decoration: const InputDecoration(
                        labelText: 'Tipo doc.',
                        isDense: true,
                      ),
                      items: [
                        for (final t in DocumentoTipo.opciones)
                          DropdownMenuItem<String>(
                            value: t,
                            child: Text(
                              t == DocumentoTipo.cedula
                                  ? 'Cédula'
                                  : t == DocumentoTipo.pasaporte
                                      ? 'Pasaporte'
                                      : 'Otro',
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(
                          () => room.tipoDoc = v ?? DocumentoTipo.cedula),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: room.docCtrl,
                      decoration: InputDecoration(
                        labelText: 'Número de documento',
                        errorText: room.error,
                        prefixIcon: room.buscando
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2),
                              )
                            : const Icon(Icons.search),
                      ),
                      onSubmitted: (_) => _buscarHuesped(room),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: room.buscando ? null : () => _buscarHuesped(room),
                    child: const Text('Buscar'),
                  ),
                ],
              )
            else ...[
              HuespedForm(
                key: ValueKey('room-${h.id}-${room.formVersion}'),
                draft: room.titular,
                mostrarDocumento: true,
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 8),
              AcompanantesSeccion(
                acompanantes: room.acompanantes,
                personas: 1 + room.acompanantes.length,
                capacidad: capacidad,
                guardando: _guardando,
                onAgregar: () => _agregarAcompanante(room),
                onEditar: (i) => _editarAcompanante(room, i),
                onEliminar: (i) =>
                    setState(() => room.acompanantes.removeAt(i)),
              ),
              const SizedBox(height: 4),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: room.colchon,
                title: const Text('Colchón adicional'),
                subtitle: Text(
                  '+ ${formatoMoneda(costoColchonAdicional)}',
                  style: const TextStyle(fontSize: 11),
                ),
                onChanged: (v) => setState(() => room.colchon = v ?? false),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Paso 3: pago grupal.
  Widget _pasoPago(BuildContext context, ColorScheme scheme) {
    final total = _totalGrupal;
    final totalCobros = _totalLineas;
    final restante = total - totalCobros;
    final sobra = restante < 0 ? -restante : 0.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: CheckinPanelSeccion(
            children: [
              const SeccionTitulo(titulo: 'Resumen del grupo'),
              const SizedBox(height: 8),
              for (final room in _rooms)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 70,
                        child: Text(
                          'H${room.habitacion.numero}',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          room.titular.etiqueta,
                          style: const TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        formatoMoneda(_costoHabitacion(room.habitacion.id)),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              if (_deudaPreviaGrupo > 0.005) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Saldos previos trasladados al grupo',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Text(
                      formatoMoneda(_deudaPreviaGrupo),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ],
              const Divider(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Total grupal',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    formatoMoneda(total),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'El cobro se aplica como pago grupal único sobre las deudas '
                  'pendientes del grupo "${_grupoSel?.nombre ?? ''}", incluidos '
                  'los saldos de estancias anteriores. Si el monto es menor, '
                  'la diferencia queda pendiente. "Dejar pendiente" registra '
                  'los check-ins sin cobrar.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (_lineas.isNotEmpty) ...[
                const SizedBox(height: 12),
                PagoLineasLista(
                  lineas: _lineas,
                  tasa: _tasaCambio,
                  onQuitar: (i) => setState(() => _lineas = [..._lineas]..removeAt(i)),
                ),
              ],
              const SizedBox(height: 12),
              PagoResumenTotales(
                total: total,
                credito: 0,
                totalCobros: totalCobros,
                restante: restante,
                sobra: sobra,
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: CheckinPanelSeccion(
            children: [
              const SeccionTitulo(titulo: 'Forma de cobro'),
              const SizedBox(height: 8),
              PagoMultiForm(
                metodos: _metodosPago,
                total: total,
                credito: 0,
                tasa: _tasaCambio,
                tasaActualizadaEn: _tasaActualizadaEn,
                onLineasChanged: (lineas) => setState(() => _lineas = lineas),
                onEditarTasa: _editarTasa,
                mostrarLineasYResumen: false,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Campo de solo lectura para elegir fecha con [showDatePicker].
class _FechaCampo extends StatelessWidget {
  const _FechaCampo({
    required this.label,
    required this.fecha,
    required this.onTap,
    this.habilitado = true,
  });

  final String label;
  final DateTime fecha;
  final VoidCallback onTap;

  /// `false` desactiva la edición (campo fijado por regla de negocio).
  final bool habilitado;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final texto = '${fecha.day.toString().padLeft(2, '0')}/'
        '${fecha.month.toString().padLeft(2, '0')}/'
        '${fecha.year}';
    final contenido = InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: Icon(
          Icons.calendar_today,
          size: 16,
          color: habilitado ? null : scheme.onSurfaceVariant,
        ),
      ),
      child: Text(
        texto,
        style: TextStyle(
          color: habilitado ? scheme.onSurface : scheme.onSurfaceVariant,
        ),
      ),
    );
    if (!habilitado) return contenido;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: contenido,
    );
  }
}
