import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/models/pos_models.dart';
import '../../../../core/models/producto.dart' as domain;
import '../../../../core/utils/modal_sizing.dart';
import '../../../../core/utils/roles_tipo_producto.dart';
import '../../../../features/inventario/data/inventario_providers.dart';
import '../../../../whatsapp/data/whatsapp_providers.dart';
import '../../../configuracion/data/configuracion_providers.dart'
    show configuracionRepoProvider;
import '../../data/pos_providers.dart';
import '../widgets/plato_imagen_field.dart';
import '../widgets/producto_selector_field.dart';

/// Alta/edición de plato con ingredientes dinámicos (port de
/// `ConfigPOSView._show_plato_dialog`). Retorna `true` si se guardó.
Future<bool> showPlatoConfigDialog(BuildContext context, {PosPlato? plato}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _PlatoConfigDialog(plato: plato),
  );
  return ok ?? false;
}

class _IngRow {
  _IngRow({this.productoId, String? producto, String? cantidad, String? unidad})
      : productoCtrl = TextEditingController(text: producto ?? ''),
        cantidadCtrl = TextEditingController(text: cantidad ?? ''),
        unidadCtrl = TextEditingController(text: unidad ?? 'unidad');

  int? productoId;
  final TextEditingController productoCtrl;
  final TextEditingController cantidadCtrl;
  final TextEditingController unidadCtrl;

  void dispose() {
    productoCtrl.dispose();
    cantidadCtrl.dispose();
    unidadCtrl.dispose();
  }
}

/// Nombre del insumo con ese id, o vacío si no está en la lista de insumos.
String _nombreInsumo(List<domain.Producto> insumos, int id) {
  for (final p in insumos) {
    if (p.id == id) return p.nombre;
  }
  return '';
}

class _PlatoConfigDialog extends ConsumerStatefulWidget {
  const _PlatoConfigDialog({this.plato});

  final PosPlato? plato;

  @override
  ConsumerState<_PlatoConfigDialog> createState() => _PlatoConfigDialogState();
}

class _PlatoConfigDialogState extends ConsumerState<_PlatoConfigDialog> {
  final _nombreCtrl = TextEditingController();
  final _precioCtrl = TextEditingController();
  final _imagenUrlCtrl = TextEditingController();
  final _ingRows = <_IngRow>[];
  int? _categoriaId;
  bool _esContorno = false;
  bool _llevaContornos = false;
  String _tipo = 'plato'; // 'plato' | 'servicio'
  File? _imagenFile; // Preview local mientras se sube la imagen
  bool _subiendoImagen = false;
  bool _cargando = true;
  bool _guardando = false;

  List<PosPlatoCategoria> _categorias = [];
  List<domain.Producto> _insumos = [];

  bool get _esEdicion => widget.plato != null;

  @override
  void initState() {
    super.initState();
    final p = widget.plato;
    _nombreCtrl.text = p?.nombre ?? '';
    _precioCtrl.text = p == null ? '' : p.precioVenta.toStringAsFixed(2);
    _imagenUrlCtrl.text = p?.imagenUrl ?? '';
    _categoriaId = p?.categoriaId;
    _esContorno = p?.esContorno ?? false;
    _llevaContornos = p?.llevaContornos ?? false;
    _tipo = p?.tipo ?? 'plato';
    _cargarDatos();
  }

  Future<void> _cargarDatos() async {
    final posRepo = ref.read(posRepoProvider)!;
    final invRepo = ref.read(inventarioRepoProvider)!;
    // Refresca el mapa nombre→rol/es_insumo desde el catálogo: el POS no
    // pasa por el shell del inventario, así que acá es donde se entera de
    // renombrados y de cambios de "puede ser ingrediente".
    try {
      await ref.read(configuracionRepoProvider)?.getTiposProductoCatalogo();
    } catch (_) {}
    final allCats = await posRepo.getPlatosCategorias();
    // Todas las categorías de platos (raíz y subcategorías). El etiquetado
    // jerárquico ya se encarga de mostrar el camino completo
    // ("PRINCIPALES > EMPANADAS") para distinguir subcategorías homónimas.
    final cats = allCats
        .where((c) => c.activo)
        .toList()
      ..sort((a, b) => _etiquetaCategoria(a).compareTo(_etiquetaCategoria(b)));
    final productos = await invRepo.getAllProductos();
    // Ingredientes posibles: los productos cuyo tipo está marcado como
    // insumo en Configuración > Tipos (uso interno, producción, feria...).
    // Los "para la venta", "Consumo" y "ninguno" no se ofrecen.
    final insumos = [
      for (final pr in productos)
        if (RolesTipoProducto.puedeSerIngrediente(pr.tipo)) pr,
    ];
    if (_esEdicion) {
      final ings = await posRepo.getIngredientes(widget.plato!.id);
      for (final i in ings) {
        final row = _IngRow(
          productoId: i.productoId,
          producto: _nombreInsumo(insumos, i.productoId),
          cantidad: i.cantidad.toString(),
          unidad: i.unidad,
        );
        _escucharProducto(row);
        _ingRows.add(row);
      }
    }
    if (!mounted) return;
    setState(() {
      _categorias = cats;
      _insumos = insumos;
      _cargando = false;
    });
  }

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _precioCtrl.dispose();
    _imagenUrlCtrl.dispose();
    for (final r in _ingRows) {
      r.dispose();
    }
    super.dispose();
  }

  /// Etiqueta de la categoría con su jerarquía de categorías de platos
  /// (`DESAYUNOS > CAFÉS`) para distinguir sub-categorías homónimas.
  String _etiquetaCategoria(PosPlatoCategoria c) {
    final nombres = <String>[c.nombre];
    int? padreId = c.platoCategoriaPadreId;
    for (var i = 0; i < 10 && padreId != null; i++) {
      PosPlatoCategoria? padre;
      for (final x in _categorias) {
        if (x.id == padreId) {
          padre = x;
          break;
        }
      }
      if (padre == null) break;
      nombres.insert(0, padre.nombre);
      padreId = padre.platoCategoriaPadreId;
    }
    return nombres.join(' > ');
  }

  /// Selecciona una imagen de la galería, la sube al servidor del bot y
  /// guarda la URL devuelta en el campo de imagen del plato.
  Future<void> _pickImagen() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    final file = File(picked.path);
    setState(() {
      _imagenFile = file;
      _subiendoImagen = true;
    });
    try {
      final waRepo = ref.read(whatsappRepoProvider);
      if (waRepo == null) {
        throw Exception('No hay conexión con el servidor del bot.');
      }
      final url = await waRepo.subirImagenPlato(
        nombreArchivo: picked.name,
        bytes: await file.readAsBytes(),
      );
      if (!mounted) return;
      setState(() => _imagenUrlCtrl.text = url);
    } catch (e) {
      if (!mounted) return;
      setState(() => _imagenFile = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo subir la imagen: $e')),
      );
    } finally {
      if (mounted) setState(() => _subiendoImagen = false);
    }
  }

  void _limpiarImagen() {
    setState(() {
      _imagenUrlCtrl.clear();
      _imagenFile = null;
    });
  }

  Future<void> _guardar() async {
    final nombre = _nombreCtrl.text.trim();
    if (nombre.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ingrese el nombre')),
      );
      return;
    }
    if (_categoriaId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Seleccione una categoría')),
      );
      return;
    }
    final imagenUrl = _imagenUrlCtrl.text.trim().isEmpty
        ? null
        : _imagenUrlCtrl.text.trim();
    final ingredientes = <({int productoId, double cantidad, String unidad})>[];
    for (final r in _ingRows) {
      final pid = r.productoId;
      final cant = double.tryParse(r.cantidadCtrl.text.trim());
      if (pid != null && cant != null) {
        ingredientes.add((
          productoId: pid,
          cantidad: cant,
          unidad: r.unidadCtrl.text.trim().isEmpty
              ? 'unidad'
              : r.unidadCtrl.text.trim(),
        ));
      }
    }
    setState(() => _guardando = true);
    final repo = ref.read(posRepoProvider)!;
    try {
      if (_esEdicion) {
        await repo.actualizarPlato(
          widget.plato!.id,
          nombre: nombre,
          categoriaId: _categoriaId,
          precioVenta: double.tryParse(_precioCtrl.text.trim()) ?? 0,
          esContorno: _esContorno,
          llevaContornos: _llevaContornos,
          tipo: _tipo,
          imagenUrl: imagenUrl,
          ingredientes: ingredientes,
        );
      } else {
        await repo.crearPlato(
          nombre,
          categoriaId: _categoriaId!,
          precioVenta: double.tryParse(_precioCtrl.text.trim()) ?? 0,
          esContorno: _esContorno,
          llevaContornos: _llevaContornos,
          tipo: _tipo,
          imagenUrl: imagenUrl,
          ingredientes: ingredientes,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al guardar: $e')),
      );
    }
  }

  /// Producto insumo elegido con ese id, o null si no está en la lista.
  domain.Producto? _productoDe(int? id) {
    if (id == null) return null;
    for (final p in _insumos) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Si se edita a mano el texto del producto, la fila deja de apuntar a un
  /// producto elegido: se suelta el id para no guardar un ingrediente cuyo
  /// texto y producto no coinciden.
  void _escucharProducto(_IngRow row) {
    row.productoCtrl.addListener(() {
      final p = _productoDe(row.productoId);
      if (p != null && row.productoCtrl.text != p.nombre) {
        row.productoId = null;
        if (mounted) setState(() {});
      }
    });
  }

  void _agregarIngRow() {
    final row = _IngRow();
    _escucharProducto(row);
    setState(() => _ingRows.add(row));
  }

  Widget _ingredientesSection() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'INGREDIENTES (productos de inventario)',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < _ingRows.length; i++) ...[
          Row(
            children: [
              Expanded(
                child: ProductoSelectorField(
                  controller: _ingRows[i].productoCtrl,
                  productos: _insumos,
                  onSelected: (p) =>
                      setState(() => _ingRows[i].productoId = p.id),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 90,
                child: TextField(
                  controller: _ingRows[i].cantidadCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Cantidad',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 90,
                child: TextField(
                  controller: _ingRows[i].unidadCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Unidad',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Quitar',
                onPressed: () => setState(() {
                  _ingRows[i].dispose();
                  _ingRows.removeAt(i);
                }),
                icon: const Icon(Icons.delete_outline, color: Color(0xFFEF5350)),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (_ingRows.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Sin ingredientes (opcional)',
              style: TextStyle(fontSize: 12, color: scheme.outline),
            ),
          ),
        TextButton.icon(
          onPressed: _agregarIngRow,
          icon: const Icon(Icons.add, size: 18, color: Color(0xFF4CAF50)),
          label: const Text('Agregar ingrediente',
              style: TextStyle(color: Color(0xFF4CAF50))),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_esEdicion ? 'Editar PosPlato' : 'Nuevo PosPlato'),
      content: SizedBox(
        width: modalContentWidth(context),
        child: _cargando
            ? const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: _nombreCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Nombre',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: _categoriaId,
                      decoration: const InputDecoration(
                        labelText: 'Categoría',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final c in _categorias)
                          DropdownMenuItem(
                            value: c.id,
                            child: Text(_etiquetaCategoria(c)),
                          ),
                      ],
                      onChanged: (v) => setState(() => _categoriaId = v),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _tipo,
                      decoration: const InputDecoration(
                        labelText: 'Tipo',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'plato',
                          child: Text('Plato (precio fijo)'),
                        ),
                        DropdownMenuItem(
                          value: 'servicio',
                          child: Text('Servicio (precio editable)'),
                        ),
                      ],
                      onChanged: (v) => setState(() => _tipo = v ?? 'plato'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _precioCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Precio de venta (\$)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Es un contorno (acompañante)'),
                      value: _esContorno,
                      onChanged: (v) => setState(() => _esContorno = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Lleva contornos (elige al vender)'),
                      value: _llevaContornos,
                      onChanged: (v) => setState(() => _llevaContornos = v),
                    ),
                    const Divider(height: 24),
                    _ingredientesSection(),
                    const Divider(height: 24),
                    PlatoImagenField(
                      controller: _imagenUrlCtrl,
                      imagenLocal: _imagenFile,
                      subiendo: _subiendoImagen,
                      onPick: _pickImagen,
                      onClear: _limpiarImagen,
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando || _cargando || _subiendoImagen
              ? null
              : _guardar,
          child: Text(_guardando ? 'Guardando…' : 'Guardar'),
        ),
      ],
    );
  }
}
