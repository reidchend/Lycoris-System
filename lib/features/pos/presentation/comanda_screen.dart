import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/pos_models.dart';
import '../../../core/utils/formato_moneda.dart';
import '../../../core/utils/snack_copiable.dart';
import '../../hosteleria/data/hosteleria_providers.dart';
import '../../hosteleria/data/cuenta_models.dart';
import '../../hosteleria/data/hostel_cuentas_repository.dart';
import '../../hosteleria/presentation/dialogs/pagar_cuenta_dialog.dart';
import '../data/pos_comanda_models.dart';
import '../data/pos_providers.dart';
import '../data/pos_responsive.dart';
import '../data/pos_session.dart';
import '../data/sesion_cerrada_error.dart';
import '../data/printer_service.dart';
import '../data/tasa_bcv_service.dart';
import '../data/ticket_escpos.dart';
import '../data/ticket_settings.dart';
import '../data/ticket_ubicacion_labels.dart';
import 'comanda_acciones.dart';
import 'dialogs/cobro_dialog.dart';
import 'dialogs/cobro_por_cliente_dialog.dart';
import 'dialogs/contornos_dialog.dart';
import 'dialogs/cuenta_item_dialog.dart';
import 'dialogs/cuentas_pendientes_dialog.dart';
import 'dialogs/eliminar_cliente_dialog.dart';
import 'dialogs/precio_servicio_dialog.dart';
import 'dialogs/renombre_cliente_dialog.dart';
import 'dialogs/ticket_preview_dialog.dart';
import 'widgets/catalogo_card.dart';
import 'widgets/clientes_bar.dart';
import 'widgets/comanda_etiqueta_cliente.dart';
import 'widgets/comanda_item_tile.dart';
import 'widgets/pop_in.dart';
import 'widgets/pos_top_bar.dart';

/// Editor de comanda (Fase 6.3 — port de `ComandaPedidoView`): catálogo
/// (categorías → sub-categorías → platos/productos, contornos) + panel de
/// items con total. El cobro/caja llega en 6.4.
class ComandaScreen extends ConsumerStatefulWidget {
  const ComandaScreen({
    super.key,
    required this.sesion,
    this.mesa,
    this.habitacion,
    this.habitacionesTexto,
    required this.onBack,
    required this.onLogout,
    this.onComandaMovida,
    this.esImpresionNativaOverride,
    this.imprimirNativoOverride,
  });

  final PosSesionActiva sesion;
  final PosMesa? mesa;
  final Habitacion? habitacion;
  final String? habitacionesTexto; // 'Particular' | '101, 103' | null
  final VoidCallback onBack;
  final VoidCallback onLogout;

  /// Inyección opcional para pruebas: evita tocar la impresora física.
  final bool Function()? esImpresionNativaOverride;
  final Future<void> Function(String dispositivo, List<int> bytes)?
      imprimirNativoOverride;

  /// Tras mover la comanda a otra casilla, reabrir con la nueva ubicación.
  final void Function(int? mesaId, int? habitacionId)? onComandaMovida;

  @override
  ConsumerState<ComandaScreen> createState() => _ComandaScreenState();
}

enum _Seccion { categorias, subcategorias, productos, platosDeCat, contornos }

class _CatalogoEntry {
  const _CatalogoEntry({
    required this.nombre,
    required this.color,
    this.subtitulo,
    this.badge = false,
    required this.onTap,
  });
  final String nombre;
  final String color;
  final String? subtitulo;
  final bool badge;
  final VoidCallback onTap;
}

class _Snapshot {
  const _Snapshot(this.seccion, this.titulo, this.tituloColor, this.catalogo);
  final _Seccion seccion;
  final String titulo;
  final String tituloColor;
  final List<_CatalogoEntry> catalogo;
}

/// Entrada para el menú de navegación rápida de categorías.
class _CategoriaRapida {
  const _CategoriaRapida({
    required this.seccion,
    required this.id,
    required this.nombre,
    required this.color,
    required this.esPos,
    required this.esPlatoCat,
  });
  final _Seccion seccion;
  final int id;
  final String nombre;
  final String color;
  final bool esPos;
  final bool esPlatoCat;
}

class _ComandaScreenState extends ConsumerState<ComandaScreen> {
  final _items = <ComandaItem>[];
  GlobalKey<AnimatedListState> _listKey = GlobalKey<AnimatedListState>();
  int? _comandaId;

  /// Sub-cuentas ("clientes") de esta comanda y la activa para altas.
  final Set<int> _clientes = {1};
  int _clienteActivo = 1;

  /// Rol de cliente de la comanda: `'Particular'` | `'101, 103'` | `null`
  /// (habitación). Arranca con lo que trae la pantalla, pero al retomar una
  /// comanda guardada manda lo que está en BD (ver [_cargarComandaExistente]):
  /// el usuario ya asignó el rol y no debe volver a elegirlo.
  String? _habitacionesTexto;

  /// Cliente cuyos productos se están viendo en la lista; `null` = todos.
  /// Al filtrar, ese cliente pasa a ser el activo (destino de los nuevos).
  int? _filtroCliente;

  double _tasa = 0;
  String _tasaFecha = '';
  bool _iniciando = true;
  bool _consultandoTasa = false;
  // Evitan que un segundo toque (o un reintento mientras la red está lenta)
  // dispare otra vez guardar/eliminar/cobrar y duplique la comanda/venta.
  bool _guardando = false;
  bool _eliminando = false;
  bool _cobrando = false;
  bool _imprimiendo = false;

  /// Cuentas pendientes de Hostelería para esta habitación (si aplica).
  List<CuentaPendienteResumen> _cuentasPendientes = [];

  /// IDs de cuentas pendientes que se han integrado a la comanda actual
  /// (se agregaron como ítems para cobrarlas junto con los productos).
  final List<int> _cuentasPendientesIncluidas = [];

  _Seccion _seccion = _Seccion.categorias;
  final _historial = <_Snapshot>[];
  String _titulo = 'CATEGORÍAS';
  String _tituloColor = '#9E9E9E';
  List<_CatalogoEntry> _catalogo = [];

  /// Categorías principales para navegación rápida (breadcrumb/directo).
  List<_CategoriaRapida> _categoriasRapidas = [];
  bool _cargandoRapidas = false;

  /// Catálogo raíz guardado para restaurar al usar navegación rápida.
  List<_CatalogoEntry> _rootCatalogo = const [];

  String get _ubicacion {
    final m = widget.mesa;
    final h = widget.habitacion;
    if (m != null) {
      final numero = m.numero.trim();
      final extras = <String>[];
      final nombre = m.nombre?.trim() ?? '';
      // Muchas mesas se llaman igual que su número ("Mesa 04" con número
      // "04"): no repetirlo en el título.
      final nombreRedundante = nombre.isEmpty ||
          nombre.toLowerCase() == numero.toLowerCase() ||
          nombre.toLowerCase() == 'mesa ${numero.toLowerCase()}';
      if (!nombreRedundante) extras.add(nombre);
      final zona = m.zona?.trim() ?? '';
      if (zona.isNotEmpty) extras.add(zona);
      return 'Mesa $numero${extras.isEmpty ? '' : ' - ${extras.join(' - ')}'}';
    }
    if (h != null) {
      final extras = <String>[];
      final piso = h.piso?.trim() ?? '';
      if (piso.isNotEmpty) extras.add(piso);
      final tipo = h.tipo?.trim() ?? '';
      if (tipo.isNotEmpty) extras.add(tipo);
      return 'Habitación ${h.numero}'
          '${extras.isEmpty ? '' : ' - ${extras.join(' - ')}'}';
    }
    return 'Comanda';
  }

  @override
  void initState() {
    super.initState();
    _habitacionesTexto = widget.habitacionesTexto;
    _iniciar();
  }

  Future<void> _iniciar() async {
    try {
      final repo = ref.read(posRepoProvider)!;
      _tasa = await repo.getTasaCambio();
      _tasaFecha = await repo.getTasaCambioFecha();
      await _cargarComandaExistente();
      await _cargarCuentasPendientes();
      await _cargarCategorias();
      await _cargarCategoriasRapidas();
    } catch (e) {
      debugPrint('[comanda] _iniciar error: $e');
    } finally {
      if (mounted) setState(() => _iniciando = false);
    }
  }

  /// Carga las cuentas pendientes de Hostelería para esta habitación, si aplica.
  /// Si hay cuentas pendientes y hay una comanda activa, pregunta al usuario
  /// si quiere integrarlas a la comanda actual para cobrarlas junto con los
  /// productos.
  Future<void> _cargarCuentasPendientes() async {
    if (widget.habitacion == null) return;
    try {
      final ventasRepo = ref.read(posVentasRepoProvider)!;
      final cuentas = await ventasRepo.getCuentasPendientesHabitacion(
        widget.habitacion!.id,
      );
      if (!mounted) return;
      setState(() {
        _cuentasPendientes = cuentas;
      });
      if (cuentas.isNotEmpty && mounted) {
        _preguntarIntegrarCuentasPendientes(cuentas);
      }
    } catch (e) {
      debugPrint('[comanda] _cargarCuentasPendientes error: $e');
    }
  }

  /// Muestra diálogo preguntando si quiere integrar las cuentas pendientes
  /// a la comanda actual. Si acepta, las agrega como ítems para cobrarlas
  /// junto con los productos.
  Future<void> _preguntarIntegrarCuentasPendientes(
    List<CuentaPendienteResumen> cuentas,
  ) async {
    final totalPendiente =
        cuentas.fold<double>(0, (s, c) => s + c.montoPendiente);
    final aceptar = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Cuentas pendientes de Hostelería'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Esta habitación tiene ${cuentas.length} cuenta${cuentas.length > 1 ? 's' : ''} pendiente${cuentas.length > 1 ? 's' : ''} por un total de ${formatoMoneda(totalPendiente)}.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            const Text(
              '¿Desea agregarlas a la comanda actual para cobrarlas junto con los productos?',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No, solo ver'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sí, agregar a la comanda'),
          ),
        ],
      ),
    );
    if (!mounted || aceptar != true) return;
    await _integrarCuentasPendientes(cuentas);
  }

  /// Agrega las cuentas pendientes como ítems especiales a la comanda actual
  /// para que se cobren junto con los productos.
  Future<void> _integrarCuentasPendientes(
    List<CuentaPendienteResumen> cuentas,
  ) async {
    for (final c in cuentas) {
      // Evitar duplicados si ya está incluida
      if (_cuentasPendientesIncluidas.contains(c.cuentaId)) continue;
      _items.add(ComandaItem(
        id: -c.cuentaId, // ID negativo para no colisionar con productos
        tipo: 'cuenta_pendiente',
        nombre: c.descripcion,
        precio: c.montoPendiente,
        cantidad: 1,
        cuenta: 1,
        cuentaNombre: c.huespedNombre.isNotEmpty ? c.huespedNombre : null,
      ));
      _cuentasPendientesIncluidas.add(c.cuentaId);
    }
    // Quitar las integradas de la lista de pendientes (para no mostrarlas dos veces)
    setState(() {
      _cuentasPendientes
          .removeWhere((c) => _cuentasPendientesIncluidas.contains(c.cuentaId));
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${cuentas.length} cuenta${cuentas.length > 1 ? 's' : ''} agregada${cuentas.length > 1 ? 's' : ''} a la comanda.',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  /// Quita una cuenta pendiente integrada de la comanda actual.
  /// La remueve de los ítems y de las cuentas incluidas, y la devuelve a
  /// la lista de cuentas pendientes para que pueda volver a integrarse.
  Future<void> _quitarCuentaPendienteDeLaComanda(
    CuentaPendienteResumen cuenta,
  ) async {
    // Remover el ítem de la comanda (id negativo)
    _items.removeWhere((i) => i.id == -cuenta.cuentaId);
    _cuentasPendientesIncluidas.remove(cuenta.cuentaId);

    // Devolverla a la lista de cuentas pendientes para mostrarla de nuevo
    setState(() {
      if (!_cuentasPendientes.any((c) => c.cuentaId == cuenta.cuentaId)) {
        _cuentasPendientes.add(cuenta);
      }
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cuenta pendiente removida de la comanda.'),
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  /// Cobra una cuenta pendiente de Hostelería desde la lista de la comanda.
  Future<void> _cobrarCuentaDesdeLista(CuentaPendienteResumen cuenta) async {
    final repo = ref.read(hosteleriaRepoProvider);
    if (repo == null) {
      mostrarSnackCopiable(
        context,
        'El módulo de cuentas de Hostelería no está disponible.',
        error: true,
      );
      return;
    }

    final item = await _buscarCuentaItemEnLista(repo.cuentas, cuenta.cuentaId);
    if (item == null) {
      mostrarSnackCopiable(
        context,
        'No se pudo encontrar la cuenta #${cuenta.cuentaId}.',
        error: true,
      );
      return;
    }

    final ok = await showPagarCuentasDialog(
      context,
      repo: repo,
      cuentas: [item],
      resumen: null,
    );
    if (!ok || !mounted) return;

    // Recargar cuentas pendientes y refrescar
    await _cargarCuentasPendientes();
    ref.invalidate(posVentasRepoProvider);
    ref.invalidate(habitacionesConCuentasPendientesProvider);
    if (mounted) setState(() {});
  }

  Future<CuentaItem?> _buscarCuentaItemEnLista(
    HostelCuentasRepository repo,
    int cuentaId,
  ) async {
    try {
      final items = await repo.listar();
      try {
        return items.firstWhere((c) => c.id == cuentaId);
      } catch (_) {
        return null;
      }
    } catch (_) {
      return null;
    }
  }

  /// Abre el diálogo de cuentas pendientes de la habitación.
  ///
  /// Si hay una comanda activa en pantalla (items sin guardar o comanda
  /// ya guardada), pide al usuario que la resuelva primero para evitar
  /// dejar dos comandas abiertas para la misma habitación.
  /// Abre el diálogo de cuentas pendientes de la habitación.
  ///
  /// Si hay una comanda activa en pantalla (items sin guardar o comanda
  /// ya guardada), obliga al usuario a guardarla o anularla primero para
  /// evitar dejar dos comandas abiertas para la misma habitación.
  Future<void> _abrirCuentasPendientes() async {
    if (widget.habitacion == null) return;

    final tieneComandaActiva = _comandaId != null || _items.isNotEmpty;
    if (!tieneComandaActiva) {
      _abrirDialogoCuentasPendientes();
      return;
    }

    final opcion = await showDialog<_OpcionComandaActiva>(
      context: context,
      builder: (_) => const _DialogoComandaActiva(),
    );
    if (!mounted || opcion == null) return;

    if (opcion == _OpcionComandaActiva.guardar) {
      await _guardar();
      if (!mounted) return;
    } else if (opcion == _OpcionComandaActiva.anular) {
      await _eliminarComanda();
      if (!mounted) return;
    }

    _abrirDialogoCuentasPendientes();
  }

  void _abrirDialogoCuentasPendientes() {
    showDialog<void>(
      context: context,
      builder: (_) => CuentasPendientesDialog(
        habitacionId: widget.habitacion!.id,
        habitacionNumero: widget.habitacion!.numero,
      ),
    );
  }

  /// Consulta la tasa BCV en línea y actualiza el total en Bs (y la guardada).
  Future<void> _refrescarTasa() async {
    if (_consultandoTasa) return;
    setState(() => _consultandoTasa = true);
    final service = TasaBcvService();
    try {
      final nueva = await service.obtenerTasaBcv();
      final anterior = _tasa;
      final repo = ref.read(posRepoProvider)!;
      await repo.setTasaCambio(nueva);
      ref.invalidate(tasaCambioProvider);
      final fecha = await repo.getTasaCambioFecha();
      final cambiada = anterior > 0 && (anterior - nueva).abs() > 0.0001;
      if (!mounted) return;
      setState(() {
        _tasa = nueva;
        _tasaFecha = fecha;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(cambiada
              ? 'Tasa actualizada: ${formatearTasa(nueva)} Bs/\$ (${service.ultimaFuente})'
              : 'Tasa sin cambios: ${formatearTasa(nueva)} Bs/\$ (${service.ultimaFuente})'),
          backgroundColor:
              cambiada ? const Color(0xFF4CAF50) : const Color(0xFFFF9800),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      mostrarSnackCopiable(context, 'No se pudo consultar la tasa: $e',
          error: true);
    } finally {
      if (mounted) setState(() => _consultandoTasa = false);
    }
  }

  // =========================================================================
  // Comanda (items + persistencia)
  // =========================================================================

  Future<void> _cargarComandaExistente() async {
    final repo = ref.read(posVentasRepoProvider)!;
    final existente = await repo.getComandaAbierta(
      mesaId: widget.mesa?.id,
      habitacionId: widget.habitacion?.id,
    );
    if (existente == null) return;
    _comandaId = existente.id;
    // La etiqueta de cliente guardada es la fuente de verdad al retomar la
    // comanda: si se abrió desde el grid de mesas (que ya no pregunta
    // Particular/Huésped cuando la mesa está ocupada) o desde la lista de
    // comandas activas, el rol asignado se recupera de la base y se mantiene
    // en el chip, en los guardados y en el ticket.
    final etiquetaGuardada = existente.habitaciones?.trim();
    if (etiquetaGuardada != null && etiquetaGuardada.isNotEmpty) {
      _habitacionesTexto = etiquetaGuardada;
    }
    _items
      ..clear()
      ..addAll(ComandaItem.listFromJson(existente.itemsJson));
    _clientes
      ..clear()
      ..add(1)
      ..addAll(_items.map((i) => i.cuenta));
  }

  /// Cierra la sesión local cuando el turno ya no está abierto en BD (fue
  /// cerrado desde otra terminal): vuelve al login en vez de seguir operando
  /// con un turno cerrado.
  void _salirPorSesionCerrada() {
    if (!mounted) return;
    mostrarSnackCopiable(
      context,
      'El turno fue cerrado desde otra terminal. Inicie sesión nuevamente.',
      error: true,
      duration: const Duration(seconds: 6),
    );
    ref.read(posSessionProvider.notifier).cerrarSesion();
  }

  Future<void> _guardar() async {
    if (_guardando || _items.isEmpty) return;
    setState(() => _guardando = true);
    try {
      final total = _total;
      String? aviso;
      final comandaId = await ref.read(posVentasRepoProvider)!.guardarComanda(
            widget.sesion.sesionId,
            [for (final i in _items) i.toJson()],
            total,
            mesaId: widget.mesa?.id,
            habitacionId: widget.habitacion?.id,
            usuarioId: widget.sesion.usuario.id,
            habitaciones: _habitacionesTexto,
            onAviso: (msg) => aviso = msg,
          );
      _comandaId = comandaId;
      ref.invalidate(mesasOcupadasProvider);
      ref.invalidate(habitacionesOcupadasProvider);
      ref.invalidate(comandasActivasProvider);
      // Invalidar proveedores de Hostelería para que el grid refleje el
      // consumo POS (comanda abierta en habitación) de inmediato.
      if (widget.habitacion?.id != null) {
        ref.invalidate(hostelComandasPosProvider);
        ref.invalidate(hostelEstadoProvider);
      }
      if (!mounted) return;
      if (aviso != null) {
        // Se guardó, pero sin la etiqueta de cliente: mostrar el aviso
        // copiable en vez del "Comanda guardada" genérico.
        mostrarSnackCopiable(context, aviso!, error: true);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Comanda guardada')));
      }
      widget.onBack();
    } on SesionCerradaError {
      _salirPorSesionCerrada();
    } catch (e) {
      if (!mounted) return;
      _snack('Error al guardar la comanda: $e', error: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _eliminarComanda() async {
    final id = _comandaId;
    if (id == null || _eliminando) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Anular comanda'),
        content: const Text(
            '¿Anular esta comanda? Esta acción no se puede deshacer.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Anular')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _eliminando = true);
    try {
      await ref.read(posVentasRepoProvider)!.eliminarComanda(id);
      _comandaId = null;
      _items.clear();
      ref.invalidate(mesasOcupadasProvider);
      ref.invalidate(habitacionesOcupadasProvider);
      ref.invalidate(comandasActivasProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Comanda anulada')));
      widget.onBack();
    } catch (e) {
      if (!mounted) return;
      _snack('Error al anular la comanda: $e', error: true);
    } finally {
      if (mounted) setState(() => _eliminando = false);
    }
  }

  Future<void> _cobrar() async {
    if (!widget.sesion.puedeCobrar) {
      _snack(
        'Cobrar solo está disponible en la PC principal (con impresora).',
        error: true,
      );
      return;
    }
    final conItems = _clientesConItems;
    if (conItems.length <= 1) {
      showDialog<bool>(
        context: context,
        builder: (ctx) => CobroDialog(
          total: _total,
          tasa: _tasa,
          tasaFecha: _tasaFecha,
          ubicacion: _ubicacion,
          onConfirm: () => _confirmarCobro(),
        ),
      );
      return;
    }
    final sel = await showCobroPorClienteDialog(
      context,
      total: _total,
      tasa: _tasa,
      ubicacion: _ubicacion,
      nombres: {
        for (final c in _clientesList)
          if (_nombreCliente(c) != null) c: _nombreCliente(c)!,
      },
      clientes: [
        for (final c in conItems)
          (
            cliente: c,
            total: _items
                .where((i) => i.cuenta == c)
                .fold<double>(0, (s, i) => s + i.subtotal),
          ),
      ],
    );
    if (sel == null || !mounted) return;
    _confirmarCobro(clientes: sel.todo ? null : {sel.cliente!});
  }

  Future<void> _confirmarCobro({Set<int>? clientes}) async {
    if (_cobrando || !mounted) return;
    final movidos = clientes == null
        ? _items.toList()
        : _items.where((i) => clientes.contains(i.cuenta)).toList();
    if (movidos.isEmpty) return;
    final restantes = clientes == null
        ? <ComandaItem>[]
        : _items.where((i) => !clientes.contains(i.cuenta)).toList();
    final esParcial = restantes.isNotEmpty;

    setState(() => _cobrando = true);
    final repo = ref.read(posVentasRepoProvider)!;
    final mesaI = widget.mesa?.id;
    final habId = widget.habitacion?.id;
    final total = movidos.fold<double>(0, (s, i) => s + i.subtotal);
    final totalRestantes = restantes.fold<double>(0, (s, i) => s + i.subtotal);
    final itemsJson = [for (final i in movidos) i.toJson()];
    final itemsComanda =
        esParcial ? [for (final i in restantes) i.toJson()] : itemsJson;
    final etiquetaCliente = (clientes != null && clientes.length == 1)
        ? _etiquetaCliente(clientes.first)
        : null;
    int? ventaId;
    try {
      final comandaId = await repo.guardarComanda(
        widget.sesion.sesionId,
        itemsComanda,
        esParcial ? totalRestantes : total,
        mesaId: mesaI,
        habitacionId: habId,
        usuarioId: widget.sesion.usuario.id,
        habitaciones: _habitacionesTexto,
      );
      final anulada = await repo.getVentaAnuladaPorComanda(comandaId);
      final ventaAnulaId = anulada?.id;
      final correlativo = await repo.siguienteCorrelativo();

      ventaId = await repo.registrarVenta(
        correlativo,
        total,
        itemsJson,
        comandaId: comandaId,
        mesaId: mesaI,
        habitacionId: habId,
        usuarioId: widget.sesion.usuario.id,
        sesionId: widget.sesion.sesionId,
        ventaAnulaId: ventaAnulaId,
        tasaBs: _tasa > 0 ? _tasa : null,
      );
      // Filtrar cuentas pendientes de los movimientos de inventario
      // (no son productos reales, no se descuenta stock)
      final itemsParaMovimientos = itemsJson
          .where((i) => (i['tipo'] as String?) != 'cuenta_pendiente')
          .toList();
      final movs = await repo.resolverMovimientosVenta(itemsParaMovimientos);
      if (movs.isNotEmpty) {
        await repo.aplicarMovimientosVenta(ventaId, movs,
            registradoPor: widget.sesion.usuario.nombre);
      }

      // Marcar las cuentas pendientes incluidas como pagadas en Hostelería
      final hostelRepo = ref.read(hosteleriaRepoProvider);
      if (hostelRepo != null && _cuentasPendientesIncluidas.isNotEmpty) {
        for (final cuentaId in _cuentasPendientesIncluidas) {
          try {
            await hostelRepo.cuentas.marcarPagada(cuentaId);
          } catch (_) {
            // Si falla, se deja para revisión manual
          }
        }
        _cuentasPendientesIncluidas.clear();
        ref.invalidate(habitacionesConCuentasPendientesProvider);
      }

      if (esParcial) {
        _comandaId = comandaId;
      } else {
        await repo.cerrarComanda(comandaId);
        _comandaId = null;
      }
      final ticketItems = [for (final i in movidos) _aTicketItem(i)];
      ref.invalidate(mesasOcupadasProvider);
      ref.invalidate(habitacionesOcupadasProvider);
      ref.invalidate(comandasActivasProvider);
      ref.invalidate(ventasProvider);
      ref.invalidate(ventasHoyProvider);
      // Ticket de cocina: mismo contenido que la copia cliente (precios por
      // producto, totales, cliente y corrección); solo cambia el rótulo.
      await _mostrarTicket(
        items: ticketItems,
        total: total,
        comandaId: comandaId,
        correlativo: correlativo,
        correccionDe: anulada?.correlativo,
        cliente: etiquetaCliente,
        esComandaCocina: true,
      );
      if (!mounted) return;
      final imprimirCliente = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Imprimir copia cliente'),
          content: const Text('¿Desea imprimir la copia para el cliente?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('No')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Sí')),
          ],
        ),
      );
      if (imprimirCliente == true && mounted) {
        await _mostrarTicket(
          items: ticketItems,
          total: total,
          comandaId: comandaId,
          correlativo: correlativo,
          correccionDe: anulada?.correlativo,
          cliente: etiquetaCliente,
          esCopiaCliente: true,
        );
      }
      if (!mounted) return;
      if (esParcial) {
        _setItems(restantes, clienteActivo: restantes.first.cuenta);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Cobrado cliente ${etiquetaCliente ?? ''}: \$${total.toStringAsFixed(2)} · '
              'quedan ${restantes.length} producto${restantes.length == 1 ? '' : 's'}'),
          backgroundColor: const Color(0xFF4CAF50),
        ));
      } else {
        _items.clear();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Comanda #${correlativo.toString().padLeft(5, '0')} cobrada'),
        ));
        widget.onBack();
      }
    } on SesionCerradaError {
      _salirPorSesionCerrada();
    } catch (ex) {
      if (ventaId != null) {
        try {
          await repo.eliminarVentaYMovimientos(ventaId);
        } catch (rollbackErr) {
          debugPrint(
              '[comanda] rollback failed for venta $ventaId: $rollbackErr');
          if (mounted) {
            mostrarSnackCopiable(
              context,
              'La venta quedó registrada pero no se pudo revertir: $rollbackErr\n'
              'Anúlala manualmente.',
              error: true,
              duration: const Duration(seconds: 8),
            );
          }
        }
      }
      if (!mounted) return;
      final msg = ex is Exception
          ? (ex.toString().replaceFirst('Exception: ', ''))
          : '$ex';
      mostrarSnackCopiable(context, 'Error al cobrar: $msg', error: true);
    } finally {
      if (mounted) setState(() => _cobrando = false);
    }
  }

  /// Deja la comanda como cuenta pendiente en Hostelería: descuenta inventario,
  /// cierra la comanda sin crear venta y registra una deuda en
  /// `hosteleria_cuentas` asociada a la reserva/ocupante de la habitación.
  ///
  /// Después de registrar la deuda imprime el ticket de la comanda
  /// (PARA COCINA, con precios, total y habitación real) para que cocina
  /// reciba y prepare el consumo cargado al huésped.
  Future<void> _dejarCuentaPendiente() async {
    if (_cobrando || !mounted) return;
    if (widget.habitacion == null) {
      _snack('Esta opción solo está disponible para habitaciones.',
          error: true);
      return;
    }
    final habId = widget.habitacion!.id;
    // Solo consumos nuevos (mismo filtro que `dejarComoCuentaPendiente`):
    // las deudas previas integradas no se vuelven a cargar ni a enviar a cocina.
    final consumosNuevos = [
      for (final i in _items)
        if (i.tipo != 'cuenta_pendiente') i,
    ];
    if (consumosNuevos.isEmpty) {
      _snack('No hay consumos nuevos para cargar a la habitación.',
          error: true);
      return;
    }
    final itemsJson = [for (final i in consumosNuevos) i.toJson()];
    final total = consumosNuevos.fold<double>(0, (s, i) => s + i.subtotal);
    // Snapshot del ticket antes de limpiar `_items`.
    final ticketItems = [for (final i in consumosNuevos) _aTicketItem(i)];

    setState(() => _cobrando = true);
    final repo = ref.read(posVentasRepoProvider)!;
    final comandaIdPrevio = _comandaId;
    int? comandaIdCuenta;
    int? cuentaId;
    try {
      try {
        if (comandaIdPrevio == null) {
          // No hay comanda guardada aún: guardar primero y luego procesar
          final nuevaComandaId = await repo.guardarComanda(
            widget.sesion.sesionId,
            itemsJson,
            total,
            habitacionId: habId,
            usuarioId: widget.sesion.usuario.id,
            habitaciones: _habitacionesTexto,
          );
          comandaIdCuenta = nuevaComandaId;
          cuentaId = await repo.dejarComoCuentaPendiente(
            comandaId: nuevaComandaId,
            habitacionId: habId,
            sesionId: widget.sesion.sesionId,
            usuarioId: widget.sesion.usuario.id,
            items: itemsJson,
            total: total,
          );
        } else {
          // Comanda ya guardada: procesar directamente
          comandaIdCuenta = comandaIdPrevio;
          cuentaId = await repo.dejarComoCuentaPendiente(
            comandaId: comandaIdPrevio,
            habitacionId: habId,
            sesionId: widget.sesion.sesionId,
            usuarioId: widget.sesion.usuario.id,
            items: itemsJson,
            total: total,
          );
        }
      } on SesionCerradaError {
        _salirPorSesionCerrada();
        return;
      } catch (ex) {
        if (!mounted) return;
        final msg = ex is Exception
            ? ex.toString().replaceFirst('Exception: ', '')
            : '$ex';
        mostrarSnackCopiable(context, 'Error al dejar cuenta pendiente: $msg',
            error: true);
        return;
      }

      // Refrescar ocupación y cuentas de Hostelería para que el grid y la
      // vista de cuentas reflejen la cuenta pendiente de inmediato.
      ref.invalidate(habitacionesOcupadasProvider);
      ref.invalidate(comandasActivasProvider);
      ref.invalidate(hostelResumenesCuentasProvider);
      ref.invalidate(hostelEstadoProvider);

      if (!mounted) return;

      // Imprimir el ticket ANTES de salir (`_mostrarTicket` requiere que la
      // pantalla siga montada para enviar a impresora o abrir el preview).
      // La deuda YA quedó registrada en Hostelería: un fallo de impresión se
      // avisa aparte y NUNCA reintenta ni revierte la carga al huésped.
      final esNativo =
          widget.esImpresionNativaOverride?.call() ?? puedeImprimirNativo;
      var impresoTicket = false;
      String? errorImpresion;
      try {
        final correlativo = await repo.siguienteCorrelativo();
        if (!mounted) return;
        impresoTicket = await _mostrarTicket(
          items: ticketItems,
          total: total,
          comandaId: comandaIdCuenta ?? 0,
          correlativo: correlativo,
          esComandaCocina: true,
        );
      } catch (e) {
        errorImpresion = '$e';
      }

      if (!mounted) return;
      final habNumero = widget.habitacion!.numero;
      final falloTicket =
          errorImpresion != null || (esNativo && !impresoTicket);
      if (falloTicket) {
        mostrarSnackCopiable(
          context,
          'Cuenta pendiente CREADA (ID $cuentaId): ${formatoMoneda(total)} '
          'cargada a la habitación $habNumero, pero no se pudo imprimir el '
          'ticket. Avisar a cocina.'
          '${errorImpresion != null ? '\nDetalle: $errorImpresion' : ''}',
          error: true,
          duration: const Duration(seconds: 12),
        );
      } else {
        mostrarSnackCopiable(
          context,
          'Cuenta pendiente creada (ID $cuentaId): ${formatoMoneda(total)} '
          'cargada a la habitación $habNumero'
          '${esNativo ? ' · Ticket enviado a la impresora.' : '.'}',
          error: false,
          duration: const Duration(seconds: 5),
        );
      }

      _comandaId = null;
      _items.clear();
      widget.onBack();
    } finally {
      if (mounted) setState(() => _cobrando = false);
    }
  }

  // =========================================================================
  // Ticket de comanda (Fase 6.6)
  // =========================================================================

  static TicketItem _aTicketItem(ComandaItem item) =>
      ticketItemDesdeComandaItem(item);

  /// Notificación breve. Con [error] se pinta como error y el texto se puede
  /// seleccionar/copiar (útil para reportar fallos de BD).
  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    if (error) {
      mostrarSnackCopiable(context, msg, error: true);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Etiqueta de mesa compartida con `PosTicketService` (mismo formato
  /// tanto si se imprime adentro como desde el panel de comandas activas).
  String get _mesaTicketLabel => mesaTicketLabel(widget.mesa);

  /// Etiqueta de habitación compartida con `PosTicketService`: usa el número
  /// real de la habitación (o la lista de habitaciones asociadas a la mesa,
  /// ignorando `'Particular'`).
  String get _habitacionTicketLabel => habitacionTicketLabel(
        habitacionesTexto: _habitacionesTexto,
        habitacion: widget.habitacion,
      );

  /// Muestra/imprime el ticket de la venta registrada (Fase 6.6 + fix
  /// plataforma): en Windows envía los bytes ESC/POS a la impresora
  /// configurada; en web muestra la vista previa con diálogo del navegador.
  ///
  /// Devuelve `true` solo si el ticket realmente se mandó a imprimir. Se usa
  /// para marcar la comanda como "En cocina".
  Future<bool> _mostrarTicket({
    required List<TicketItem> items,
    required double total,
    required int comandaId,
    int? correlativo,
    int? correccionDe,
    String? cliente,
    bool esCopiaCliente = false,
    bool esComandaCocina = false,
  }) async {
    final header = await cargarMembrete(ref.read(posRepoProvider)!);
    final lineas = construirTicketPreview(
      items: items,
      total: total,
      comandaId: comandaId,
      correlativo: correlativo,
      correccionDe: correccionDe,
      tasa: _tasa > 0 ? _tasa : null,
      cajero: widget.sesion.usuario.nombre,
      mesa: _mesaTicketLabel,
      habitacion: _habitacionTicketLabel,
      cliente: cliente,
      header: header,
      esCopiaCliente: esCopiaCliente,
      esComandaCocina: esComandaCocina,
    );
    if (!mounted) return false;

    if (widget.esImpresionNativaOverride?.call() ?? puedeImprimirNativo) {
      // Windows: enviar bytes ESC/POS raw a la impresora configurada.
      final bytes = construirTicketEscpos(
        items: items,
        total: total,
        comandaId: comandaId,
        correlativo: correlativo,
        correccionDe: correccionDe,
        tasa: _tasa > 0 ? _tasa : null,
        cajero: widget.sesion.usuario.nombre,
        mesa: _mesaTicketLabel,
        habitacion: _habitacionTicketLabel,
        cliente: cliente,
        header: header,
        esCopiaCliente: esCopiaCliente,
        esComandaCocina: esComandaCocina,
      );
      final dispositivo = await getPrinterDevice(ref.read(posRepoProvider)!);
      final imprimir =
          widget.imprimirNativoOverride ?? imprimirTicketNativo;
      try {
        await imprimir(dispositivo ?? '', bytes);
        _snack('Ticket enviado a la impresora');
        return true;
      } catch (e) {
        _snack('Error de impresión:\n$e', error: true);
        return false;
      }
    }

    // Web: vista previa + diálogo del navegador. En Android nativo no hay
    // impresión real (printHtml es no-op), así que no se marca "En cocina".
    final impreso = await showTicketPreview(context, lineas: lineas);
    return kIsWeb && impreso;
  }

  /// Imprime una copia de la comanda actual con el rótulo PARA COCINA, en
  /// cualquier momento sin tener que cobrar. Mismo contenido que el ticket de
  /// cobro: precios por producto, total en $ y total en Bs.
  ///
  /// Se bloquea mientras dura la impresión para evitar doble toque y tickets
  /// duplicados.
  Future<void> _imprimirComanda() async {
    if (_imprimiendo || _items.isEmpty || !mounted) return;
    setState(() => _imprimiendo = true);
    try {
      final ticketItems = [for (final i in _items) _aTicketItem(i)];
      final repo = ref.read(posVentasRepoProvider)!;
      final correlativo = await repo.siguienteCorrelativo();
      final comandaId = _comandaId ?? 0;
      final impreso = await _mostrarTicket(
        items: ticketItems,
        total: _total,
        comandaId: comandaId,
        correlativo: correlativo,
        esComandaCocina: true,
      );
      if (!impreso || comandaId <= 0) return;

      // Marca "En cocina" para todas las terminales (el home deja de
      // resaltarla como nueva). Si la migración no está aplicada, la comanda
      // igual se imprimió: solo se pierde la marca visual.
      final marcada = await repo.marcarComandaImpresa(comandaId);
      ref.invalidate(comandasActivasProvider);
      if (!marcada && mounted) {
        mostrarSnackCopiable(
          context,
          'La comanda se imprimió, pero no se pudo marcar "En cocina": falta '
          'la columna pos_comandas.impresa_en. Aplique la migración '
          '20261115000000_pos_comandas_impresa_en.sql.',
          error: true,
          duration: const Duration(seconds: 8),
        );
      }

      // Regresa al inicio despu��s de imprimir
      if (mounted) widget.onBack();
    } finally {
      if (mounted) setState(() => _imprimiendo = false);
    }
  }

  // =========================================================================
  // Catálogo: navegación
  // =========================================================================

  void _ir(_Seccion s) {
    _historial.add(
      _Snapshot(_seccion, _titulo, _tituloColor, List.of(_catalogo)),
    );
    setState(() => _seccion = s);
  }

  void _volver() {
    if (_historial.isEmpty) {
      _cargarCategorias();
      return;
    }
    final prev = _historial.removeLast();
    setState(() {
      _seccion = prev.seccion;
      _titulo = prev.titulo;
      _tituloColor = prev.tituloColor;
      _catalogo = prev.catalogo;
    });
  }

  Future<void> _cargarCategorias() async {
    final repo = ref.read(posRepoProvider)!;
    final cats = await repo.getCategoriasPos();
    final platosCats = await repo.getPlatosCategorias(soloActivas: true);
    final contornos = await repo.getContornosActivos();

    final contornoCatIds = {for (final ct in contornos) ct.categoriaId};
    final rootPlatosCats = platosCats
        .where((c) =>
            c.categoriaPadreId == null &&
            c.posCategoriaPadreId == null &&
            c.platoCategoriaPadreId == null &&
            !contornoCatIds.contains(c.id))
        .toList();

    final entries = <_CatalogoEntry>[
      for (final c in cats)
        _CatalogoEntry(
          nombre: c.nombre,
          color: c.color,
          onTap: () => _clickCategoria(c.id, c.color, c.nombre, esPos: false),
        ),
      // Las categorías de platos raíz (DESAYUNOS, PIZZAS, ...) van directo a
      // la raíz; ya no hay una entrada "PLATOS" que las agrupe.
      for (final c in rootPlatosCats)
        _CatalogoEntry(
          nombre: c.nombre,
          color: c.color,
          onTap: () => _clickPlatoCategoria(c.id, c.color, c.nombre),
        ),
      if (contornos.isNotEmpty)
        _CatalogoEntry(
          nombre: 'CONTORNOS',
          color: '#26A69A',
          onTap: _cargarContornos,
        ),
    ];

    _rootCatalogo = List.of(entries);
    _historial.clear();
    setState(() {
      _seccion = _Seccion.categorias;
      _titulo = 'CATEGORÍAS';
      _tituloColor = '#9E9E9E';
      _catalogo = entries;
    });
  }

  /// Carga las categorías principales para el menú de navegación rápida.
  Future<void> _cargarCategoriasRapidas() async {
    if (_cargandoRapidas) return;
    setState(() => _cargandoRapidas = true);
    try {
      final repo = ref.read(posRepoProvider)!;
      final cats = await repo.getCategoriasPos();
      final platosCats = await repo.getPlatosCategorias(soloActivas: true);
      final contornos = await repo.getContornosActivos();
      final contornoCatIds = {for (final ct in contornos) ct.categoriaId};
      final rootPlatosCats = platosCats
          .where((c) =>
              c.categoriaPadreId == null &&
              c.posCategoriaPadreId == null &&
              c.platoCategoriaPadreId == null &&
              !contornoCatIds.contains(c.id))
          .toList();

      final resultado = <_CategoriaRapida>[];
      for (final c in cats) {
        resultado.add(_CategoriaRapida(
          seccion: _Seccion.categorias,
          id: c.id,
          nombre: c.nombre,
          color: c.color,
          esPos: false,
          esPlatoCat: false,
        ));
      }
      for (final c in rootPlatosCats) {
        resultado.add(_CategoriaRapida(
          seccion: _Seccion.platosDeCat,
          id: c.id,
          nombre: c.nombre,
          color: c.color,
          esPos: false,
          esPlatoCat: true,
        ));
      }
      if (contornos.isNotEmpty) {
        resultado.add(const _CategoriaRapida(
          seccion: _Seccion.contornos,
          id: -1,
          nombre: 'CONTORNOS',
          color: '#26A69A',
          esPos: false,
          esPlatoCat: false,
        ));
      }
      if (!mounted) return;
      setState(() {
        _categoriasRapidas = resultado;
      });
    } catch (e) {
      debugPrint('[comanda] _cargarCategoriasRapidas error: $e');
    } finally {
      if (mounted) setState(() => _cargandoRapidas = false);
    }
  }

  /// Abre un diálogo con las categorías principales para navegar directamente
  /// a cualquiera sin tener que volver al inicio.
  Future<void> _mostrarNavegacionRapida() async {
    if (_categoriasRapidas.isEmpty) {
      await _cargarCategoriasRapidas();
    }
    if (!mounted || _categoriasRapidas.isEmpty) return;
    final acento = _colorHex(_tituloColor);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ir a categoría', style: TextStyle(fontSize: 16)),
        content: SizedBox(
          width: double.maxFinite,
          height: 400,
          child: _cargandoRapidas
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  itemCount: _categoriasRapidas.length,
                  itemBuilder: (_, i) {
                    final c = _categoriasRapidas[i];
                    return ListTile(
                      leading: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: _colorHex(c.color),
                          shape: BoxShape.circle,
                        ),
                      ),
                      title:
                          Text(c.nombre, style: const TextStyle(fontSize: 14)),
                      onTap: () {
                        Navigator.pop(ctx);
                        _navegarARapida(c);
                      },
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  /// Navega a una categoría del menú rápido.
  ///
  /// Reinicia el historial al catálogo raíz antes de entrar, de modo que al
  /// pulsar "atrás" se regrese a la vista principal de categorías y no a la
  /// rama visitada anteriormente.
  void _navegarARapida(_CategoriaRapida c) async {
    _historial.clear();
    if (mounted) {
      setState(() {
        _seccion = _Seccion.categorias;
        _titulo = 'CATEGORÍAS';
        _tituloColor = '#9E9E9E';
        if (_rootCatalogo.isNotEmpty) {
          _catalogo = List.of(_rootCatalogo);
        }
      });
    }
    if (c.esPlatoCat) {
      await _clickPlatoCategoria(c.id, c.color, c.nombre);
    } else if (c.seccion == _Seccion.contornos) {
      await _cargarContornos();
    } else {
      await _clickCategoria(c.id, c.color, c.nombre, esPos: c.esPos);
    }
  }

  Future<void> _clickCategoria(
    int id,
    String color,
    String nombre, {
    required bool esPos,
  }) async {
    final repo = ref.read(posRepoProvider)!;
    final subcats = await repo.getSubcategorias(
      categoriaPadreId: esPos ? null : id,
      posCategoriaPadreId: esPos ? id : null,
    );
    if (subcats.isNotEmpty) {
      await _cargarSubcategorias(subcats, id, color, nombre);
      return;
    }
    await _cargarProductos(id, color, nombre);
  }

  Future<void> _cargarSubcategorias(
    List<PosPlatoCategoria> subcats,
    int padreId,
    String color,
    String nombre,
  ) async {
    final repo = ref.read(posRepoProvider)!;
    final prods = await repo.getProductosPos(categoriaId: padreId);
    final entries = <_CatalogoEntry>[
      for (final sc in subcats)
        _CatalogoEntry(
          nombre: sc.nombre,
          color: sc.color,
          onTap: () => _clickPlatoCategoria(sc.id, sc.color, sc.nombre),
        ),
      if (prods.isNotEmpty) ...[
        const _CatalogoEntry(
          nombre: 'PRODUCTOS',
          color: '#4CAF50',
          onTap: _noop,
        ),
        for (final p in prods)
          _CatalogoEntry(
            nombre: p.nombre,
            color: '#4CAF50',
            subtitulo: '\$${p.precioVenta.toStringAsFixed(2)}',
            onTap: () => _agregarItem(
                id: p.id,
                nombre: p.nombre,
                precio: p.precioVenta,
                tipo: 'producto'),
          ),
      ],
    ];
    _ir(_Seccion.subcategorias);
    setState(() {
      _titulo = '$nombre > Sub-categorías';
      _tituloColor = color;
      _catalogo = entries;
    });
  }

  Future<void> _cargarProductos(
      int categoriaId, String color, String nombre) async {
    final repo = ref.read(posRepoProvider)!;
    final prods = await repo.getProductosPos(categoriaId: categoriaId);
    final entries = [
      for (final p in prods)
        _CatalogoEntry(
          nombre: p.nombre,
          color: color,
          subtitulo: '\$${p.precioVenta.toStringAsFixed(2)}',
          onTap: () => _agregarItem(
              id: p.id,
              nombre: p.nombre,
              precio: p.precioVenta,
              tipo: 'producto'),
        ),
    ];
    _ir(_Seccion.productos);
    setState(() {
      _titulo = nombre.toUpperCase();
      _tituloColor = color;
      _catalogo = entries;
    });
  }

  /// Entra a una categoría de platos (raíz o anidada): muestra sus
  /// sub-categorías —si tiene— y sus platos.
  Future<void> _clickPlatoCategoria(
      int categoriaId, String color, String nombre) async {
    final repo = ref.read(posRepoProvider)!;
    final subcats =
        await repo.getSubcategorias(platoCategoriaPadreId: categoriaId);
    final platos = await repo.getPlatos(
        soloActivos: true, categoriaId: categoriaId, esContorno: false);
    final entries = <_CatalogoEntry>[
      for (final sc in subcats)
        _CatalogoEntry(
          nombre: sc.nombre,
          color: sc.color,
          onTap: () => _clickPlatoCategoria(sc.id, sc.color, sc.nombre),
        ),
      if (subcats.isNotEmpty && platos.isNotEmpty)
        _CatalogoEntry(
          nombre: 'PLATOS',
          color: color,
          onTap: _noop,
        ),
      for (final p in platos)
        _CatalogoEntry(
          nombre: p.nombre,
          color: color,
          subtitulo: '\$${p.precioVenta.toStringAsFixed(2)}',
          badge: p.llevaContornos,
          onTap: () => _agregarItem(
              id: p.id,
              nombre: p.nombre,
              precio: p.precioVenta,
              tipo: p.tipo,
              llevaContornos: p.llevaContornos),
        ),
    ];
    _ir(_Seccion.platosDeCat);
    setState(() {
      _titulo = nombre.toUpperCase();
      _tituloColor = color;
      _catalogo = entries;
    });
  }

  Future<void> _cargarContornos() async {
    final repo = ref.read(posRepoProvider)!;
    final contornos = await repo.getContornosActivos();
    final entries = [
      for (final c in contornos)
        _CatalogoEntry(
          nombre: c.nombre,
          color: '#26A69A',
          subtitulo: '\$${c.precioVenta.toStringAsFixed(2)}',
          onTap: () => _agregarItem(
              id: c.id,
              nombre: c.nombre,
              precio: c.precioVenta,
              tipo: 'contorno'),
        ),
    ];
    _ir(_Seccion.contornos);
    setState(() {
      _titulo = 'CONTORNOS';
      _tituloColor = '#26A69A';
      _catalogo = entries;
    });
  }

  // =========================================================================
  // Items
  // =========================================================================

  Future<void> _agregarItem({
    required int id,
    required String nombre,
    required double precio,
    required String tipo,
    bool llevaContornos = false,
  }) async {
    double precioFinal = precio;
    // Servicio: el usuario debe introducir el monto manualmente (ej. delivery).
    if (tipo == 'servicio') {
      if (!mounted) return;
      final monto = await showPrecioServicioDialog(
        context,
        nombreServicio: nombre,
        precioSugerido: precio,
      );
      if (!mounted || monto == null) return;
      precioFinal = monto;
    }
    if (llevaContornos) {
      final contornos = await ref.read(posRepoProvider)!.getContornosActivos();
      if (contornos.isNotEmpty) {
        if (!mounted) return;
        final seleccionados = await showContornosDialog(
            context, _platoStub(id, nombre), contornos);
        if (seleccionados.isEmpty) return;
        _agregarItemConContornos(id, nombre, precio, seleccionados);
        return;
      }
    }
    for (final item in _items) {
      if (item.id == id &&
          item.tipo == tipo &&
          item.cuenta == _clienteActivo &&
          !item.tieneContornos) {
        setState(() => item.cantidad++);
        return;
      }
    }
    setState(() {
      _items.add(ComandaItem(
        id: id,
        tipo: tipo,
        nombre: nombre,
        precio: precio,
        cantidad: 1,
        cuenta: _clienteActivo,
      ));
    });
    _listKey.currentState?.insertItem(_items.length - 1);
  }

  void _agregarItemConContornos(
      int id, String nombre, double precio, List<ContornoSeleccion> contornos) {
    for (final item in _items) {
      if (item.id == id &&
          item.tipo == 'plato' &&
          item.cuenta == _clienteActivo &&
          !item.tieneContornos) {
        setState(() => item.cantidad++);
        return;
      }
    }
    setState(() {
      _items.add(ComandaItem(
        id: id,
        tipo: 'plato',
        nombre: nombre,
        precio: precio,
        cantidad: 1,
        cuenta: _clienteActivo,
        contornos: [
          for (final c in contornos)
            (id: c.plato.id, nombre: c.plato.nombre, cantidad: c.cantidad),
        ],
      ));
    });
    _listKey.currentState?.insertItem(_items.length - 1);
  }

  PosPlato _platoStub(int id, String nombre) => PosPlato(
        id: id,
        nombre: nombre,
        categoriaId: 0,
        precioVenta: 0,
        activo: true,
        esContorno: false,
        llevaContornos: true,
      );

  void _cambiarCantidad(int idx, int delta) {
    if (idx < 0 || idx >= _items.length) return;
    setState(() =>
        _items[idx].cantidad = (_items[idx].cantidad + delta).clamp(1, 9999));
  }

  void _eliminarItem(int idx) {
    if (idx < 0 || idx >= _items.length) return;
    final item = _items[idx];
    setState(() {
      _items.removeAt(idx);
      _sanearFiltro();
    });
    _listKey.currentState?.removeItem(
      idx,
      (ctx, anim) => SizeTransition(
        sizeFactor: anim,
        child: FadeTransition(opacity: anim, child: _itemTile(item, idx)),
      ),
      duration: const Duration(milliseconds: 250),
    );
  }

  // =========================================================================
  // Clientes (sub-cuentas) y acciones de casilla
  // =========================================================================

  List<int> get _clientesList => _clientes.toList()..sort();

  List<int> get _clientesConItems {
    final con = _items.map((i) => i.cuenta).toSet().toList()..sort();
    return con;
  }

  /// Nombre personalizado del cliente (si se le puso uno en algún producto).
  String? _nombreCliente(int c) {
    for (final i in _items) {
      if (i.cuenta == c &&
          i.cuentaNombre != null &&
          i.cuentaNombre!.isNotEmpty) {
        return i.cuentaNombre;
      }
    }
    return null;
  }

  /// Nombre visible del cliente: su nombre personalizado o "Cliente N".
  String _etiquetaCliente(int c) => _nombreCliente(c) ?? 'Cliente $c';

  /// Subtotal en $ que lleva cada sub-cuenta.
  Map<int, double> get _subtotalesClientes {
    final m = <int, double>{};
    for (final i in _items) {
      m.update(i.cuenta, (s) => s + i.subtotal, ifAbsent: () => i.subtotal);
    }
    return m;
  }

  void _pruneClientes() {
    final conItems = _items.map((i) => i.cuenta).toSet();
    _clientes.removeWhere(
        (c) => c != 1 && c != _clienteActivo && !conItems.contains(c));
    _sanearFiltro();
  }

  /// Mantiene el invariante del filtro: si está activo debe coincidir con el
  /// cliente activo y debe haber productos (si no, la barra con el chip
  /// "Todos" desaparece y el usuario quedaría viendo una lista vacía sin
  /// poder salir).
  void _sanearFiltro() {
    if (_filtroCliente != null &&
        (_items.isEmpty || _filtroCliente != _clienteActivo)) {
      _filtroCliente = null;
    }
  }

  /// Reemplaza la lista de ítems (cambio masivo: separar, fusionar, cobro
  /// parcial). Se recrea la clave de la AnimatedList para re-sincronizar el
  /// conteo de una sola vez.
  void _setItems(List<ComandaItem> nuevos, {int? clienteActivo}) {
    final activo = clienteActivo ?? _clienteActivo;
    _listKey = GlobalKey<AnimatedListState>();
    setState(() {
      _items
        ..clear()
        ..addAll(nuevos);
      _clientes
        ..clear()
        ..add(1)
        ..addAll(nuevos.map((i) => i.cuenta))
        ..add(activo);
      _clienteActivo = activo;
      _sanearFiltro();
    });
  }

  void _nuevoCliente() {
    final nuevo = _clientesList.isEmpty
        ? 1
        : _clientesList.reduce((a, b) => a > b ? a : b) + 1;
    setState(() {
      _clientes.add(nuevo);
      _clienteActivo = nuevo;
      _filtroCliente = nuevo;
    });
  }

  /// Filtra la lista para ver solo los productos de [c] y lo hace el cliente
  /// activo (destino de los productos nuevos). Con `null` se ven todos.
  void _filtrarCliente(int? c) {
    setState(() {
      _filtroCliente = c;
      if (c != null) _clienteActivo = c;
    });
  }

  /// Pone (o quita) un nombre personalizado al cliente [c]. El nombre se
  /// guarda en cada uno de sus productos, así que viaja con la comanda.
  Future<void> _renombrarCliente(int c) async {
    if (c == 1) return;
    final nuevo = await showRenombreClienteDialog(
      context,
      numero: c,
      nombreInicial: _nombreCliente(c),
    );
    if (nuevo == null || !mounted) return;
    setState(() {
      for (final i in _items) {
        if (i.cuenta == c) i.cuentaNombre = nuevo.isEmpty ? null : nuevo;
      }
    });
    _persistirSilencioso();
  }

  /// Elimina el cliente [c] (nunca el base). Si tiene productos, elige
  /// moverlos a otro cliente o eliminarlos.
  Future<void> _eliminarCliente(int c) async {
    if (c == 1) return;
    final etiqueta = _etiquetaCliente(c);
    final propios = _items.where((i) => i.cuenta == c).toList();
    final destinos = [
      for (final otro in _clientesList)
        if (otro != c) (cliente: otro, etiqueta: _etiquetaCliente(otro)),
    ];
    final res = await showEliminarClienteDialog(
      context,
      etiqueta: etiqueta,
      cantidadItems: propios.length,
      destinos: destinos,
    );
    if (res == null || !mounted) return;

    if (res.vaciar) {
      // Resincroniza la AnimatedList completa (mismo patrón que el cobro).
      _setItems(
        _items.where((i) => i.cuenta != c).toList(),
        clienteActivo: _clienteActivo == c ? 1 : _clienteActivo,
      );
    } else {
      final destino = res.moverA!;
      final nombreDestino = _nombreCliente(destino);
      setState(() {
        for (final i in propios) {
          i
            ..cuenta = destino
            ..cuentaNombre = nombreDestino;
        }
        _clientes.remove(c);
        if (_clienteActivo == c) _clienteActivo = destino;
        _sanearFiltro();
      });
    }
    _persistirSilencioso();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$etiqueta eliminado')));
  }

  Future<void> _asignarCliente(int idx) async {
    if (idx < 0 || idx >= _items.length) return;
    final item = _items[idx];
    final res = await showCuentaItemDialog(
      context,
      item: item,
      clientes: _clientesList,
      nombres: {
        for (final c in _clientesList)
          if (_nombreCliente(c) != null) c: _nombreCliente(c)!,
      },
    );
    if (res == null || !mounted) return;

    final clienteOriginal = item.cuenta;
    final totalOriginal = item.cantidad;
    if (res.cantidad >= totalOriginal) {
      if (clienteOriginal == res.cliente) return;
      setState(() {
        item.cuenta = res.cliente;
        _clientes.add(res.cliente);
        _pruneClientes();
      });
      return;
    }
    if (clienteOriginal == res.cliente) return;

    final resto = ComandaItem(
      id: item.id,
      tipo: item.tipo,
      nombre: item.nombre,
      precio: item.precio,
      cantidad: totalOriginal - res.cantidad,
      contornos: item.contornos,
      cuenta: clienteOriginal,
    );
    setState(() {
      item.cantidad = res.cantidad;
      item.cuenta = res.cliente;
      _clientes.add(res.cliente);
      _items.insert(idx + 1, resto);
      _pruneClientes();
    });
    _listKey.currentState?.insertItem(idx + 1);
  }

  /// Mueve una cantidad de un ítem a otro cliente.
  /// Abre el diálogo de selección de cliente y cantidad para trasladar.
  Future<void> _moverItemACliente(int idx) async {
    if (idx < 0 || idx >= _items.length) return;
    final item = _items[idx];
    // Clientes disponibles excluyendo el cliente actual del ítem
    final clientesDestino =
        _clientesList.where((c) => c != item.cuenta).toList();
    if (clientesDestino.isEmpty) return;
    final nombres = {
      for (final c in clientesDestino)
        if (_nombreCliente(c) != null) c: _nombreCliente(c)!,
    };
    final res = await showCuentaItemDialog(
      context,
      item: item,
      clientes: clientesDestino,
      nombres: nombres,
    );
    if (res == null || !mounted) return;
    final clienteOriginal = item.cuenta;
    final totalOriginal = item.cantidad;
    if (res.cantidad >= totalOriginal) {
      // Mover todo el ítem al nuevo cliente
      setState(() {
        item.cuenta = res.cliente;
        _clientes.add(res.cliente);
        _pruneClientes();
      });
      return;
    }
    if (clienteOriginal == res.cliente) return;
    // Trasladar solo una parte: reducir el original y crear uno nuevo con el nuevo cliente
    final resto = ComandaItem(
      id: item.id,
      tipo: item.tipo,
      nombre: item.nombre,
      precio: item.precio,
      cantidad: totalOriginal - res.cantidad,
      contornos: item.contornos,
      cuenta: clienteOriginal,
    );
    setState(() {
      item.cantidad = res.cantidad;
      item.cuenta = res.cliente;
      _clientes.add(res.cliente);
      _items.insert(idx + 1, resto);
      _pruneClientes();
    });
    _listKey.currentState?.insertItem(idx + 1);
  }

  /// Mueve una cantidad de un ítem a otro cliente desde el arrastre.
  /// Recibe el índice del ítem y el cliente destino.
  Future<void> _trasladarItemArrastre(int idx, int clienteDestino) async {
    if (idx < 0 || idx >= _items.length) return;
    final item = _items[idx];
    final clienteOriginal = item.cuenta;
    final totalOriginal = item.cantidad;
    if (clienteOriginal == clienteDestino) return;

    // Si el ítem tiene más de una cantidad, preguntar cuánto trasladar
    int cantidadATrasladar = totalOriginal;
    if (totalOriginal > 1) {
      final res = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Trasladar cantidad'),
          content: SizedBox(
            width: 300,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('¿Cuánta cantidad trasladar?',
                    style: TextStyle(fontSize: 13)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    IconButton(
                      onPressed: cantidadATrasladar > 1
                          ? () => setState(() => cantidadATrasladar--)
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('$cantidadATrasladar',
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold)),
                    IconButton(
                      onPressed: cantidadATrasladar < totalOriginal
                          ? () => setState(() => cantidadATrasladar++)
                          : null,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, cantidadATrasladar),
              child: const Text('Trasladar'),
            ),
          ],
        ),
      );
      if (res == null || !mounted) return;
      cantidadATrasladar = res;
    }

    if (cantidadATrasladar >= totalOriginal) {
      // Mover todo el ítem al nuevo cliente
      setState(() {
        item.cuenta = clienteDestino;
        _clientes.add(clienteDestino);
        _pruneClientes();
      });
      return;
    }

    // Trasladar solo una parte
    final resto = ComandaItem(
      id: item.id,
      tipo: item.tipo,
      nombre: item.nombre,
      precio: item.precio,
      cantidad: totalOriginal - cantidadATrasladar,
      contornos: item.contornos,
      cuenta: clienteOriginal,
    );
    setState(() {
      item.cantidad = cantidadATrasladar;
      item.cuenta = clienteDestino;
      _clientes.add(clienteDestino);
      _items.insert(idx + 1, resto);
      _pruneClientes();
    });
    _listKey.currentState?.insertItem(idx + 1);
  }

  /// Guarda la comanda sin salir de la pantalla (para operar sobre una comanda
  /// todavía no persistida). Devuelve el id o `null` si falla.
  Future<int?> _persistirSilencioso() async {
    if (_items.isEmpty) return _comandaId;
    try {
      final id = await ref.read(posVentasRepoProvider)!.guardarComanda(
            widget.sesion.sesionId,
            [for (final i in _items) i.toJson()],
            _total,
            mesaId: widget.mesa?.id,
            habitacionId: widget.habitacion?.id,
            usuarioId: widget.sesion.usuario.id,
            habitaciones: _habitacionesTexto,
          );
      _comandaId = id;
      ref.invalidate(comandasActivasProvider);
      return id;
    } on SesionCerradaError {
      _salirPorSesionCerrada();
      return null;
    } catch (e) {
      if (mounted) _snack('Error al guardar: $e', error: true);
      return null;
    }
  }

  Future<void> _moverComanda() async {
    if (_items.isEmpty) {
      _snack('No hay productos en la comanda.');
      return;
    }
    final id = _comandaId ?? await _persistirSilencioso();
    if (id == null || id <= 0 || !mounted) return;
    await moverComandaFlow(
      context,
      ref,
      comandaId: id,
      etiqueta: _ubicacion,
      mesaActual: widget.mesa?.id,
      habitacionActual: widget.habitacion?.id,
      onMovida: (m, h) => widget.onComandaMovida?.call(m, h),
    );
  }

  Future<void> _separarComanda() async {
    if (_items.length < 2) {
      _snack('Se necesitan al menos 2 productos para separar.');
      return;
    }
    final id = _comandaId ?? await _persistirSilencioso();
    if (id == null || id <= 0 || !mounted) return;
    final restantes = await separarComandaFlow(
      context,
      ref,
      comandaId: id,
      items: List.of(_items),
      sesionId: widget.sesion.sesionId,
      mesaActual: widget.mesa?.id,
      habitacionActual: widget.habitacion?.id,
    );
    if (restantes == null || !mounted) return;
    _setItems(restantes);
    if (restantes.isEmpty) {
      _comandaId = null;
      widget.onBack();
    }
  }

  Future<void> _fusionarComanda() async {
    final id = _comandaId ?? await _persistirSilencioso();
    if (id == null || id <= 0 || !mounted) return;
    await fusionarComandaFlow(context, ref,
        comandaId: id, etiqueta: _ubicacion);
    if (!mounted) return;
    await _recargarComanda(id);
  }

  Future<void> _recargarComanda(int id) async {
    try {
      final c = await ref.read(posVentasRepoProvider)!.getComanda(id);
      if (c == null || !mounted) return;
      _setItems(ComandaItem.listFromJson(c.itemsJson));
    } catch (e) {
      debugPrint('[comanda] _recargarComanda error: $e');
    }
  }

  double get _total => _items.fold(0, (s, i) => s + i.subtotal);

  static void _noop() {}

  // =========================================================================
  // UI
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          PosTopBar(
            usuario: widget.sesion.usuario,
            titulo: _ubicacion,
            mostrarPerfil: false,
            actions: [
              ComandaEtiquetaCliente(
                habitaciones: _habitacionesTexto,
              ),
              PopupMenuButton<String>(
                tooltip: 'Acciones de comanda',
                icon: const Icon(Icons.more_vert),
                onSelected: (v) {
                  if (v == 'mover') _moverComanda();
                  if (v == 'separar') _separarComanda();
                  if (v == 'fusionar') _fusionarComanda();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'mover',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.drive_file_move_outline),
                      title: Text('Mover a otra casilla'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'separar',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.call_split),
                      title: Text('Separar productos…'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'fusionar',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.merge_type),
                      title: Text('Fusionar con…'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          Expanded(
            child: _iniciando
                ? const Center(child: CircularProgressIndicator())
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: PosResponsive.panelComandaAncho(context),
                        child: _panelComanda(),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: _panelCatalogo()),
                    ],
                  ),
          ),
          _franjaBotones(),
        ],
      ),
    );
  }

  Widget _panelComanda() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              const Text(
                'COMANDA',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF4CAF50).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    '${_items.length}',
                    key: ValueKey(_items.length),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF4CAF50),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_items.isNotEmpty)
          ClientesBar(
            clientes: _clientesList,
            activo: _clienteActivo,
            filtro: _filtroCliente,
            nombres: {
              for (final c in _clientesList)
                if (_nombreCliente(c) != null) c: _nombreCliente(c)!,
            },
            onSelect: _filtrarCliente,
            onVerTodos: () => setState(() => _filtroCliente = null),
            onNuevo: _nuevoCliente,
            onRenombrar: _renombrarCliente,
            onEliminar: _eliminarCliente,
            onItemDropped: (itemData, clienteDestino) => _trasladarItemArrastre(
                itemData['index'] as int, clienteDestino),
          ),
        Expanded(
          child: Column(
            children: [
              // Lista de productos de la comanda
              if (_items.isEmpty && _cuentasPendientes.isEmpty)
                const Center(
                  child: Text(
                    'Seleccione productos',
                    style: TextStyle(fontStyle: FontStyle.italic),
                  ),
                )
              else
                Flexible(
                  child: _items.isEmpty
                      ? const SizedBox.shrink()
                      : _filtroCliente == null
                          ? AnimatedList.separated(
                              key: _listKey,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              initialItemCount: _items.length,
                              separatorBuilder: (_, __, ___) =>
                                  const SizedBox(height: 4),
                              removedSeparatorBuilder: (_, __, ___) =>
                                  const SizedBox(height: 4),
                              itemBuilder: (context, i, anim) => SizeTransition(
                                sizeFactor: anim,
                                child: FadeTransition(
                                    opacity: anim,
                                    child: _itemTile(_items[i], i)),
                              ),
                            )
                          : _listaFiltrada(),
                ),
              // Cuentas pendientes de Hostelería (deudas no pagadas)
              if (_cuentasPendientes.isNotEmpty) ...[
                const Divider(height: 1),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline,
                          size: 16, color: Color(0xFFFFA000)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Cuentas pendientes de Hostelería',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ..._cuentasPendientes.map(
                  (c) => _CuentaPendienteEnListaTile(
                    cuenta: c,
                    onCobrar: _cobrarCuentaDesdeLista,
                    onQuitar: () => _quitarCuentaPendienteDeLaComanda(c),
                  ),
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  const Text('TOTAL:',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  Text(
                    '\$${_total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF4CAF50),
                    ),
                  ),
                ],
              ),
              if (_filtroCliente != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Viendo solo a ${_etiquetaCliente(_filtroCliente!)} · '
                    '\$${(_subtotalesClientes[_filtroCliente] ?? 0).toStringAsFixed(2)}',
                    style: const TextStyle(
                        fontSize: 11, fontStyle: FontStyle.italic),
                  ),
                ),
              Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Consultar tasa BCV',
                    onPressed: _consultandoTasa ? null : _refrescarTasa,
                    icon: _consultandoTasa
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh,
                            size: 16, color: Color(0xFFF57C00)),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      _tasa > 0
                          ? 'Tasa: ${formatearTasa(_tasa)} Bs/\$'
                          : 'Sin tasa',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  Text(
                    _tasa > 0 ? 'Bs ${formatearBs(_total * _tasa)}' : 'Bs --',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF26A69A),
                    ),
                  ),
                ],
              ),
              if (_tasaFecha.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Actualizada: ${_tasaFecha.substring(0, 10)}',
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _itemTile(ComandaItem item, int i, {int? colorIdx}) {
    return ComandaItemTile(
      item: item,
      // colorIdx = posición en la vista (para el cebreado); `i` = índice real
      // sobre _items, el que usan +/−/eliminar/reasignar.
      index: colorIdx ?? i,
      onMenos: () => _cambiarCantidad(i, -1),
      onMas: () => _cambiarCantidad(i, 1),
      onEliminar: () => _eliminarItem(i),
      // Con filtro activo todos los ítems son del mismo cliente: el badge
      // "Cliente N" sería ruido.
      mostrarCliente: _clientes.length > 1 && _filtroCliente == null,
      onCliente: () => _asignarCliente(i),
      // Botón "Mover" solo si hay más de un cliente y no hay filtro activo
    );
  }

  /// Lista de productos mostrada cuando hay un filtro de cliente activo:
  /// solo los ítems de ese cliente, con sus **índices reales** sobre `_items`
  /// (los +/−/eliminar/reasignar siguen operando igual). Si el cliente no
  /// tiene productos, ofrece volver a la vista completa.
  Widget _listaFiltrada() {
    final visibles = indicesVisibles(_items, _filtroCliente);
    if (visibles.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${_etiquetaCliente(_filtroCliente!)} no tiene productos '
              'todavía',
              style: const TextStyle(fontStyle: FontStyle.italic),
            ),
            const SizedBox(height: 4),
            const Text(
              'Los productos que seleccione entran aquí',
              style: TextStyle(fontSize: 11),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => _filtrarCliente(null),
              icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
              label: const Text('Ver todos los productos'),
            ),
          ],
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      itemCount: visibles.length,
      separatorBuilder: (_, __) => const SizedBox(height: 4),
      itemBuilder: (context, j) =>
          _itemTile(_items[visibles[j]], visibles[j], colorIdx: j),
    );
  }

  Widget _panelCatalogo() {
    final scheme = Theme.of(context).colorScheme;
    final showBack = _seccion != _Seccion.categorias;
    final acento = _colorHex(_tituloColor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
          decoration: BoxDecoration(
            color: acento.withValues(alpha: 0.08),
            border: Border(
                bottom: BorderSide(color: acento.withValues(alpha: 0.25))),
          ),
          child: Row(
            children: [
              if (showBack)
                IconButton(
                  tooltip: 'Volver',
                  onPressed: _volver,
                  icon: const Icon(Icons.arrow_back),
                ),
              if (!showBack || _categoriasRapidas.isNotEmpty)
                IconButton(
                  tooltip: 'Ir a categoría',
                  onPressed: _cargandoRapidas ? null : _mostrarNavegacionRapida,
                  icon: _cargandoRapidas
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.category, size: 20),
                ),
              Container(
                width: 4,
                height: 22,
                decoration: BoxDecoration(
                  color: acento,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _titulo,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: acento,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _catalogo.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.category_outlined,
                          size: 50, color: scheme.onSurfaceVariant),
                      const SizedBox(height: 8),
                      const Text('No hay elementos'),
                    ],
                  ),
                )
              : GridView.extent(
                  padding: const EdgeInsets.all(12),
                  maxCrossAxisExtent: 150,
                  childAspectRatio: 1.0,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  children: [
                    for (var i = 0; i < _catalogo.length; i++)
                      PopIn(
                        delay: Duration(milliseconds: (i > 11 ? 11 : i) * 25),
                        child: CatalogoCard(
                          nombre: _catalogo[i].nombre,
                          color: _catalogo[i].color,
                          subtitulo: _catalogo[i].subtitulo,
                          badge: _catalogo[i].badge,
                          onTap: _catalogo[i].onTap,
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _franjaBotones() {
    final tieneItems = _items.isNotEmpty;
    final ocupado = _guardando || _eliminando || _cobrando || _imprimiendo;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        children: [
          const Spacer(),
          SizedBox(
            height: PosResponsive.botonAltura(context),
            child: OutlinedButton.icon(
              onPressed: ocupado ? null : widget.onBack,
              icon: const Icon(Icons.cancel, color: Color(0xFFEF5350)),
              label: const Text('Cancelar'),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: PosResponsive.botonAltura(context),
            child: OutlinedButton.icon(
              onPressed:
                  (_comandaId == null || ocupado) ? null : _eliminarComanda,
              icon: _eliminando
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.delete_outline, color: Color(0xFFEF5350)),
              label: const Text('Anular'),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: PosResponsive.botonAltura(context),
            child: OutlinedButton.icon(
              onPressed:
                  (_comandaId != null && !ocupado) ? _imprimirComanda : null,
              icon: _imprimiendo
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.print_outlined),
              label: const Text('Imprimir comanda'),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: PosResponsive.botonAltura(context),
            child: FilledButton.icon(
              onPressed: (tieneItems && !ocupado) ? _guardar : null,
              icon: _guardando
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.save_outlined),
              label: const Text('Guardar'),
            ),
          ),
          // "Dejar como cuenta pendiente": solo para habitaciones con reserva ocupada
          if (widget.habitacion != null) ...[
            const SizedBox(width: 8),
            Tooltip(
              message:
                  'Cargar el consumo a la cuenta del huésped en Hostelería '
                  '(descuenta inventario, no genera venta)',
              child: SizedBox(
                height: PosResponsive.botonAltura(context),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF00695C), // teal oscuro
                  ),
                  onPressed:
                      (tieneItems && !ocupado && widget.habitacion != null)
                          ? _dejarCuentaPendiente
                          : null,
                  icon: _cobrando // reutiliza el mismo estado de loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.account_balance_wallet_outlined),
                  label: const Text('Cuenta pendiente'),
                ),
              ),
            ),
            // Ver cuentas pendientes existentes de esta habitación
            if (_cuentasPendientes.isNotEmpty) ...[
              const SizedBox(width: 8),
              Tooltip(
                message:
                    'Ver cuentas pendientes de Hostelería y cobrarlas desde el POS',
                child: SizedBox(
                  height: PosResponsive.botonAltura(context),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFFA000),
                    ),
                    onPressed: ocupado ? null : () => _abrirCuentasPendientes(),
                    icon: const Icon(Icons.error_outline, size: 16),
                    label: const Text('Cuentas pendientes'),
                  ),
                ),
              ),
            ],
          ],
          const SizedBox(width: 8),
          Tooltip(
            message: widget.sesion.puedeCobrar
                ? 'Cobrar comanda'
                : 'Cobrar solo desde la PC principal (con impresora)',
            child: SizedBox(
              height: PosResponsive.botonAltura(context),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF4CAF50),
                ),
                onPressed: (widget.sesion.puedeCobrar && tieneItems && !ocupado)
                    ? _cobrar
                    : null,
                icon: _cobrando
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.payments_outlined),
                label: const Text('Cobrar'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _colorHex(String hex) {
    final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    return v == null ? const Color(0xFF9E9E9E) : Color(0xFF000000 | v);
  }
}

/// Opción del usuario cuando hay una comanda activa y quiere ver cuentas pendientes.
enum _OpcionComandaActiva { guardar, anular }

/// Diálogo mostrado cuando hay una comanda activa en pantalla y el usuario
/// intenta acceder a las cuentas pendientes de la habitación.
class _DialogoComandaActiva extends StatelessWidget {
  const _DialogoComandaActiva();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Comanda activa'),
      content: const Text(
        'Tienes una comanda cargada en esta habitación. '
        '¿Qué deseas hacer antes de ver las cuentas pendientes?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _OpcionComandaActiva.anular),
          child: const Text('Anular comanda'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _OpcionComandaActiva.guardar),
          child: const Text('Guardar comanda'),
        ),
      ],
    );
  }
}

/// Fila de una cuenta pendiente mostrada dentro de la lista de la comanda.
/// Fila de una cuenta pendiente mostrada dentro de la lista de la comanda.
/// Permite al mesonero cobrar la deuda o quitarla de la comanda actual.
class _CuentaPendienteEnListaTile extends StatelessWidget {
  const _CuentaPendienteEnListaTile({
    required this.cuenta,
    required this.onCobrar,
    this.onQuitar,
  });

  final CuentaPendienteResumen cuenta;
  final ValueChanged<CuentaPendienteResumen> onCobrar;
  final VoidCallback? onQuitar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final esDeComandaPos = cuenta.comandaId != null;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: const Icon(Icons.account_balance_wallet_outlined,
            size: 20, color: Color(0xFFFFA000)),
        title: Text(
          cuenta.descripcion,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          cuenta.huespedNombre.isNotEmpty
              ? cuenta.huespedNombre
              : esDeComandaPos
                  ? 'Comanda #${cuenta.comandaId}'
                  : 'Cuenta pendiente',
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatoMoneda(cuenta.montoPendiente),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: Colors.redAccent,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: () => onCobrar(cuenta),
                  icon: const Icon(Icons.payments_outlined, size: 14),
                  label: const Text('Cobrar'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF4CAF50),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                if (onQuitar != null) ...[
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    onPressed: onQuitar,
                    icon: const Icon(Icons.remove_circle_outline, size: 14),
                    label: const Text('Quitar'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: scheme.error,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
