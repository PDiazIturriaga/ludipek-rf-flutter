// ignore_for_file: invalid_use_of_protected_member
// Devoluciones (logística inversa, script 154).
// No hay orden de devolución previa: se abre en el andén con la factura rechazada, la OV o la guía.
// Cada producto entra a ZONA-DEV en cuarentena con su checklist y su clase:
//   A = óptimo (vuelve a stock) · B = reacondicionable (ZONA-REACOND) · C = merma (ZONA-MERMA).
// Al cerrar, el WMS hace la disposición y el PC avisa a facturación para la nota de crédito.
part of '../main.dart';

class _DevolucionesRf extends StatefulWidget {
  final void Function(String texto, {Color color}) notificar;
  final String Function(Object e) mensajeError;
  const _DevolucionesRf({required this.notificar, required this.mensajeError});
  @override
  State<_DevolucionesRf> createState() => _DevolucionesRfState();
}

class _DevolucionesRfState extends State<_DevolucionesRf> {
  static const _color = Color(0xFFB45309);
  static const _fondo = Color(0xFFFFFBEB);
  static const _origenes = [
    ['RECHAZO_ENTREGA', 'Rechazo en la entrega'],
    ['DEVOLUCION_CLIENTE', 'Devolución del cliente'],
    ['RETIRO_PROGRAMADO', 'Retiro programado'],
  ];
  static const _motivos = [
    ['CLIENTE_NO_RECIBE', 'Cliente no recibe (local cerrado, sin cita, OC vencida)'],
    ['ERROR_DESPACHO', 'Error de despacho (producto o cantidad)'],
    ['PRODUCTO_DANADO', 'Producto dañado'],
    ['VENCIMIENTO', 'Vencido o vencimiento corto'],
    ['RECHAZO_COMERCIAL', 'Rechazo comercial (precio, sin pedido)'],
    ['ARREPENTIMIENTO', 'Arrepentimiento de compra'],
    ['OTRO', 'Otro (explicar en observación)'],
  ];

  // Lista y devolución actual
  List<Map<String, dynamic>> _abiertas = [];
  Map<String, dynamic>? _dev;
  bool _cargando = false, _guardando = false, _nueva = false;

  // Nueva devolución
  String _origen = 'RECHAZO_ENTREGA';
  String? _motivo;
  Map<String, dynamic>? _docInfo;
  final _txtDoc = TextEditingController();
  final _txtTransp = TextEditingController();
  final _txtPatente = TextEditingController();
  final _txtObs = TextEditingController();

  // Producto que se está recibiendo
  Map<String, dynamic>? _prod;
  final _txtCodigo = TextEditingController();
  final _txtLote = TextEditingController();
  final _txtVenc = TextEditingController();
  final _txtCajas = TextEditingController();
  final _txtSueltas = TextEditingController();
  final _txtObsLinea = TextEditingController();
  bool _okEmpaque = true, _okSello = true, _okVenc = true, _okProducto = true;
  String _clase = 'A';
  bool _claseManual = false;
  List<String> _avisos = [];

  String _t(dynamic v) => (v ?? '').toString().trim();
  int _n(dynamic v) => (num.tryParse('${v ?? 0}') ?? 0).toInt();
  String _usuario() => (usuarioActivo?['usuario'] ?? 'APP_RF').toString();

  @override
  void initState() {
    super.initState();
    _cargarAbiertas();
  }

  @override
  void dispose() {
    for (final c in [_txtDoc, _txtTransp, _txtPatente, _txtObs, _txtCodigo, _txtLote, _txtVenc, _txtCajas, _txtSueltas, _txtObsLinea]) {
      c.dispose();
    }
    super.dispose();
  }

  String _error(Object e) {
    final m = e is PostgrestException ? e.message : e.toString();
    if (m.contains('Could not find') || m.contains('find the function')) return 'Falta ejecutar el script 154 en Supabase.';
    return m.replaceFirst('WMS: ', '');
  }

  Future<String?> _escanear(String titulo) =>
      showDialog<String>(context: context, builder: (_) => _DialogoEscanerVivo(titulo: titulo));

  Map<String, dynamic> _mapa(dynamic r) => r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};

  List<Map<String, dynamic>> _lista(dynamic r) =>
      r is List ? r.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

  // ---------------------------------------------------------------- datos
  Future<void> _cargarAbiertas() async {
    setState(() => _cargando = true);
    try {
      final dynamic r = await supabase.rpc('wms_dev_abiertas', params: {'p_bodega': bodegaActiva});
      if (mounted) setState(() => _abiertas = _lista(r));
    } catch (e) {
      if (mounted) widget.notificar(_error(e), color: Colors.red);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _abrirExistente(int id) async {
    setState(() => _cargando = true);
    try {
      final dynamic r = await supabase.rpc('wms_dev_detalle', params: {'p_id': id});
      if (mounted) setState(() { _dev = _mapa(r); _limpiarProducto(); });
    } catch (e) {
      if (mounted) widget.notificar(_error(e), color: Colors.red);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _buscarDocumento([String? valor]) async {
    final doc = (valor ?? _txtDoc.text).trim().toUpperCase();
    if (doc.isEmpty) return;
    _txtDoc.text = doc;
    FocusScope.of(context).unfocus();
    setState(() { _cargando = true; _docInfo = null; });
    try {
      final dynamic r = await supabase.rpc('wms_dev_buscar_documento', params: {'p_bodega': bodegaActiva, 'p_documento': doc});
      final m = _mapa(r);
      if (!mounted) return;
      setState(() {
        _docInfo = m;
        if (_txtTransp.text.trim().isEmpty) _txtTransp.text = _t(m['conductor']);
        if (_txtPatente.text.trim().isEmpty) _txtPatente.text = _t(m['patente']);
      });
    } catch (e) {
      if (mounted) widget.notificar(_error(e), color: Colors.red);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _abrirNueva() async {
    final doc = _txtDoc.text.trim();
    if (doc.isEmpty) { widget.notificar('Escanee o escriba la factura, OV o guía.', color: _color); return; }
    if (_motivo == null) { widget.notificar('Elija el motivo de la devolución.', color: _color); return; }
    if (_motivo == 'OTRO' && _txtObs.text.trim().length < 4) {
      widget.notificar('Con motivo "Otro" escriba la observación.', color: _color);
      return;
    }
    if (_guardando) return;
    setState(() => _guardando = true);
    try {
      final dynamic r = await supabase.rpc('wms_dev_abrir', params: {
        'p_bodega': bodegaActiva, 'p_origen': _origen, 'p_documento': doc, 'p_motivo': _motivo,
        'p_transportista': _txtTransp.text.trim(), 'p_patente': _txtPatente.text.trim(),
        'p_observacion': _txtObs.text.trim(), 'p_usuario': _usuario(),
      });
      final m = _mapa(r);
      if (!mounted) return;
      widget.notificar(m['continuada'] == true
          ? 'Ya había una devolución abierta con ese documento: se continúa ${_t(m['codigo'])}.'
          : 'Devolución ${_t(m['codigo'])} abierta. Ahora escanee los productos.', color: const Color(0xFF047857));
      setState(() { _dev = m; _nueva = false; _limpiarNueva(); _limpiarProducto(); });
    } catch (e) {
      if (mounted) widget.notificar(_error(e), color: Colors.red);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _leerProducto(String valor) async {
    final gs1 = leerCodigoProducto(valor);
    final cod = (gs1['codigo'] ?? '').trim().toUpperCase();
    if (cod.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() { _cargando = true; _prod = null; _avisos = []; });
    try {
      final dynamic r = await supabase.rpc('wms_maestra_identificar_codigo', params: {'p_codigo': cod});
      final m = _mapa(r);
      if (!mounted) return;
      if (m['existe'] != true) {
        widget.notificar('El código $cod no está en la maestra. Revíselo con el supervisor.', color: Colors.red);
        return;
      }
      setState(() {
        _prod = m;
        _txtCodigo.text = cod;
        if ((gs1['lote'] ?? '').isNotEmpty) _txtLote.text = gs1['lote']!;
        if ((gs1['vencimiento'] ?? '').isNotEmpty) _txtVenc.text = gs1['vencimiento']!;
        final desp = _despachadoDe(_t(m['sku']));
        if (_txtLote.text.trim().isEmpty && desp != null) {
          final lotes = _lotesDespachados(desp);
          if (lotes.length == 1) _txtLote.text = lotes.first;
        }
      });
      if (_despachadoDe(_t(m['sku'])) == null && _despachado().isNotEmpty) {
        widget.notificar('Atención: ${_t(m['sku'])} no venía en la OV ${_t(_dev?['numero_ov'])}.', color: _color);
      }
    } catch (e) {
      if (mounted) widget.notificar(_error(e), color: Colors.red);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _guardarLinea() async {
    final dev = _dev;
    final prod = _prod;
    if (dev == null || prod == null) return;
    final cajas = int.tryParse(_txtCajas.text.trim()) ?? 0;
    final sueltas = int.tryParse(_txtSueltas.text.trim()) ?? 0;
    if (cajas <= 0 && sueltas <= 0) { widget.notificar('Indique cuántas cajas o unidades vienen.', color: _color); return; }
    if (_clase == 'C' && _txtObsLinea.text.trim().length < 3) {
      widget.notificar('Para merma (C) escriba qué tiene el producto.', color: _color);
      return;
    }
    if (_guardando) return;
    setState(() => _guardando = true);
    try {
      final dynamic r = await supabase.rpc('wms_dev_registrar_linea', params: {
        'p_devolucion_id': _n(dev['id']), 'p_sku': _t(prod['sku']), 'p_lote': _txtLote.text.trim(),
        'p_vencimiento': _txtVenc.text.trim(), 'p_cajas': cajas, 'p_sueltas': sueltas, 'p_clase': _clase,
        'p_checklist': {'empaque': _okEmpaque, 'sello': _okSello, 'vencimiento': _okVenc, 'producto': _okProducto},
        'p_observacion': _txtObsLinea.text.trim(), 'p_usuario': _usuario(),
      });
      final m = _mapa(r);
      if (!mounted) return;
      final avisos = (m['avisos'] is List) ? (m['avisos'] as List).map((e) => e.toString()).toList() : <String>[];
      widget.notificar('${_t(prod['sku'])}: ${_n(m['unidades_linea'])} UN en cuarentena (clase $_clase).',
          color: avisos.isEmpty ? const Color(0xFF047857) : _color);
      setState(() { _dev = m; _limpiarProducto(); _avisos = avisos; });
    } catch (e) {
      if (mounted) widget.notificar(_error(e), color: Colors.red);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _quitarLinea(Map<String, dynamic> l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Quitar este producto?'),
        content: Text('${_t(l['sku'])} · ${_n(l['unidades'])} UN · clase ${_t(l['clase'])}. Sale de la cuarentena.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('NO')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('QUITAR', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final dynamic r = await supabase.rpc('wms_dev_quitar_linea', params: {'p_linea_id': _n(l['id']), 'p_usuario': _usuario()});
      if (mounted) setState(() => _dev = _mapa(r));
    } catch (e) {
      if (mounted) widget.notificar(_error(e), color: Colors.red);
    }
  }

  Future<void> _cerrar() async {
    final dev = _dev;
    if (dev == null) return;
    final res = _mapa(dev['resumen']);
    if (_n(res['lineas']) == 0) { widget.notificar('Agregue al menos un producto antes de cerrar.', color: _color); return; }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cerrar ${_t(dev['codigo'])}'),
        content: Text('${_n(res['lineas'])} producto(s) · ${_n(res['unidades'])} UN\n\n'
            'A (vuelve a stock): ${_n(res['unidades_a'])} UN\n'
            'B (reacondicionar): ${_n(res['unidades_b'])} UN\n'
            'C (merma): ${_n(res['unidades_c'])} UN\n\n'
            'Después de cerrar no se pueden agregar productos.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('VOLVER')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('CERRAR DEVOLUCIÓN')),
        ],
      ),
    );
    if (ok != true || _guardando) return;
    setState(() => _guardando = true);
    try {
      final dynamic r = await supabase.rpc('wms_dev_cerrar', params: {'p_devolucion_id': _n(dev['id']), 'p_usuario': _usuario()});
      if (!mounted) return;
      setState(() => _dev = _mapa(r));
      widget.notificar('Devolución cerrada. Siga las tareas de abajo.', color: const Color(0xFF047857));
      _cargarAbiertas();
    } catch (e) {
      if (mounted) widget.notificar(_error(e), color: Colors.red);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  // ---------------------------------------------------------------- ayudas
  void _limpiarNueva() {
    _txtDoc.clear(); _txtTransp.clear(); _txtPatente.clear(); _txtObs.clear();
    _docInfo = null; _motivo = null; _origen = 'RECHAZO_ENTREGA';
  }

  void _limpiarProducto() {
    _prod = null;
    for (final c in [_txtCodigo, _txtLote, _txtVenc, _txtCajas, _txtSueltas, _txtObsLinea]) {
      c.clear();
    }
    _okEmpaque = true; _okSello = true; _okVenc = true; _okProducto = true;
    _clase = 'A'; _claseManual = false; _avisos = [];
  }

  String _claseSugerida() {
    if (!_okProducto || !_okSello || !_okVenc) return 'C';
    if (!_okEmpaque) return 'B';
    return 'A';
  }

  void _cambiarCheck(void Function() cambio) {
    setState(() {
      cambio();
      final sug = _claseSugerida();
      if (!_claseManual || (_clase == 'A' && sug != 'A')) {
        _clase = sug;
        _claseManual = false;
      }
    });
  }

  List<Map<String, dynamic>> _despachado() => _lista(_dev?['despachado']);

  Map<String, dynamic>? _despachadoDe(String sku) {
    final s = sku.toUpperCase();
    for (final d in _despachado()) {
      final x = _t(d['sku']).toUpperCase();
      if (x == s || x.split('-').first == s) return d;
    }
    return null;
  }

  List<String> _lotesDespachados(Map<String, dynamic> d) => _t(d['lotes'])
      .split(RegExp(r'[,;]'))
      .map((x) => x.replaceAll(RegExp(r'\(.*?\)'), '').trim().toUpperCase())
      .where((x) => x.isNotEmpty)
      .toSet()
      .toList();

  String _nombreOrigen(String k) => _origenes.firstWhere((o) => o[0] == k, orElse: () => [k, k])[1];
  String _nombreMotivo(String k) => _motivos.firstWhere((o) => o[0] == k, orElse: () => [k, k])[1];

  Color _colorClase(String c) => c == 'A' ? const Color(0xFF047857) : (c == 'B' ? const Color(0xFFB45309) : const Color(0xFFDC2626));

  // ---------------------------------------------------------------- pantalla
  @override
  Widget build(BuildContext context) {
    final dev = _dev;
    return RefreshIndicator(
      onRefresh: _cargarAbiertas,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 40),
        children: [
          if (_cargando) const LinearProgressIndicator(),
          if (dev == null && !_nueva) ..._vistaInicio(),
          if (dev == null && _nueva) _vistaNueva(),
          if (dev != null) ..._vistaDevolucion(dev),
        ],
      ),
    );
  }

  Widget _caja({required Widget child, Color borde = const Color(0xFFE2E8F0), Color fondo = Colors.white}) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(14), border: Border.all(color: borde)),
        child: child,
      );

  Widget _titulo(IconData icono, String texto) => Row(children: [
        Icon(icono, color: _color),
        const SizedBox(width: 8),
        Expanded(child: Text(texto, style: const TextStyle(fontWeight: FontWeight.w900, color: _color))),
      ]);

  List<Widget> _vistaInicio() => [
        _caja(
          fondo: _fondo,
          borde: const Color(0xFFFDE68A),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _titulo(Icons.assignment_return_rounded, 'DEVOLUCIONES Y RECHAZOS'),
            const SizedBox(height: 4),
            const Text('Lo devuelto queda en cuarentena (ZONA-DEV) hasta revisarlo. Nunca lo mezcle con la recepción de proveedores.',
                style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: _color, foregroundColor: Colors.white),
                onPressed: () => setState(() { _nueva = true; _limpiarNueva(); }),
                icon: const Icon(Icons.add_rounded),
                label: const Text('NUEVA DEVOLUCIÓN', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ]),
        ),
        Text('EN RECEPCIÓN (${_abiertas.length})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF475569))),
        const SizedBox(height: 6),
        if (_abiertas.isEmpty && !_cargando)
          const Padding(padding: EdgeInsets.all(8), child: Text('No hay devoluciones abiertas.', style: TextStyle(color: Color(0xFF64748B)))),
        ..._abiertas.map((d) => Card(
              child: ListTile(
                leading: const Icon(Icons.assignment_return_outlined, color: _color),
                title: Text('${_t(d['codigo'])} · ${_t(d['cliente']).isEmpty ? _t(d['documento']) : _t(d['cliente'])}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text('${_nombreOrigen(_t(d['origen']))} · doc ${_t(d['documento'])}\n'
                    '${_n(d['lineas'])} producto(s) · ${_n(d['unidades'])} UN · ${_t(d['creado_por'])}',
                    style: const TextStyle(fontSize: 11.5)),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _abrirExistente(_n(d['id'])),
              ),
            )),
      ];

  Widget _vistaNueva() {
    final info = _docInfo;
    return _caja(
      borde: const Color(0xFFFDE68A),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _titulo(Icons.assignment_return_rounded, 'NUEVA DEVOLUCIÓN')),
          TextButton(onPressed: () => setState(() => _nueva = false), child: const Text('VOLVER')),
        ]),
        const SizedBox(height: 8),
        const Text('1. ¿Cómo llega?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: _origenes.map((o) => ChoiceChip(
              label: Text(o[1], style: TextStyle(color: _origen == o[0] ? Colors.white : const Color(0xFF0F172A), fontWeight: FontWeight.w600)),
              selected: _origen == o[0],
              selectedColor: _color,
              onSelected: (_) => setState(() => _origen = o[0]),
            )).toList()),
        const SizedBox(height: 12),
        const Text('2. Documento que trae la mercadería', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _txtDoc,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.search,
              onSubmitted: _buscarDocumento,
              decoration: const InputDecoration(labelText: 'Factura, OV o guía', border: OutlineInputBorder(), isDense: true),
            ),
          ),
          IconButton(
            tooltip: 'Escanear documento',
            icon: const Icon(Icons.qr_code_scanner_rounded, color: _color),
            onPressed: () async {
              final c = await _escanear('Factura, OV o guía');
              if (c != null && c.trim().isNotEmpty) _buscarDocumento(c);
            },
          ),
          IconButton(tooltip: 'Buscar', icon: const Icon(Icons.search_rounded), onPressed: () => _buscarDocumento()),
        ]),
        if (info != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: info['encontrado'] == true ? const Color(0xFFECFDF5) : const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              info['encontrado'] == true
                  ? 'Encontrado: ${_t(info['cliente'])}\nFactura ${_t(info['numero_factura']).isEmpty ? '-' : _t(info['numero_factura'])}'
                    ' · OV ${_t(info['numero_ov']).isEmpty ? '-' : _t(info['numero_ov'])}'
                    ' · ${(info['lineas'] is List) ? (info['lineas'] as List).length : 0} producto(s) despachados'
                    '${(info['devoluciones_previas'] is List && (info['devoluciones_previas'] as List).isNotEmpty) ? '\nYa tiene ${(info['devoluciones_previas'] as List).length} devolución(es) registrada(s).' : ''}'
                  : 'No está en el WMS. Se registra igual con este documento (sin validar contra lo despachado).',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        const SizedBox(height: 12),
        const Text('3. Motivo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          value: _motivo,
          isExpanded: true,
          decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, labelText: 'Motivo declarado'),
          items: _motivos.map((m) => DropdownMenuItem<String>(value: m[0], child: Text(m[1], overflow: TextOverflow.ellipsis))).toList(),
          onChanged: (v) => setState(() => _motivo = v),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _txtTransp,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Transportista o conductor', border: OutlineInputBorder(), isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: TextField(
              controller: _txtPatente,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Patente', border: OutlineInputBorder(), isDense: true),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        TextField(
          controller: _txtObs,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Observación (opcional)', border: OutlineInputBorder(), isDense: true),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: _color, foregroundColor: Colors.white),
            onPressed: _guardando ? null : _abrirNueva,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(_guardando ? 'ABRIENDO...' : 'ABRIR Y RECIBIR PRODUCTOS', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
      ]),
    );
  }

  List<Widget> _vistaDevolucion(Map<String, dynamic> dev) {
    final cerrada = _t(dev['estado']) == 'CERRADA';
    final res = _mapa(dev['resumen']);
    final lineas = _lista(dev['lineas']);
    return [
      _caja(
        fondo: _fondo,
        borde: const Color(0xFFFDE68A),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: _titulo(Icons.assignment_return_rounded, '${_t(dev['codigo'])} · ${cerrada ? 'CERRADA' : 'EN RECEPCIÓN'}')),
            TextButton(
              onPressed: () { setState(() { _dev = null; _limpiarProducto(); }); _cargarAbiertas(); },
              child: const Text('SALIR'),
            ),
          ]),
          Text('${_t(dev['cliente']).isEmpty ? 'Cliente sin identificar' : _t(dev['cliente'])}',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('${_nombreOrigen(_t(dev['origen']))} · ${_nombreMotivo(_t(dev['motivo']))}\n'
              'Documento ${_t(dev['documento'])}'
              '${_t(dev['numero_factura']).isEmpty ? '' : ' · Factura ${_t(dev['numero_factura'])}'}'
              '${_t(dev['numero_ov']).isEmpty ? '' : ' · OV ${_t(dev['numero_ov'])}'}',
              style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
          const SizedBox(height: 8),
          Text('${_n(res['lineas'])} producto(s) · ${_n(res['unidades'])} UN   ·   '
              'A ${_n(res['unidades_a'])} · B ${_n(res['unidades_b'])} · C ${_n(res['unidades_c'])}',
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
        ]),
      ),
      if (cerrada) _tarjetaTareas(dev),
      if (!cerrada && _despachado().isNotEmpty) _tarjetaDespachado(lineas),
      if (!cerrada) _tarjetaProducto(),
      if (_avisos.isNotEmpty)
        _caja(
          fondo: const Color(0xFFFFF7ED),
          borde: const Color(0xFFFDBA74),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('REVISAR (quedó registrado)', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFC2410C))),
            ..._avisos.map((a) => Text('• $a', style: const TextStyle(fontSize: 12))),
          ]),
        ),
      if (lineas.isNotEmpty)
        Text('RECIBIDO (${lineas.length})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF475569))),
      ...lineas.map((l) {
        final c = _t(l['clase']);
        final alerta = l['en_despacho'] == false || l['lote_coincide'] == false;
        return Card(
          child: ListTile(
            leading: CircleAvatar(backgroundColor: _colorClase(c), foregroundColor: Colors.white,
                child: Text(c, style: const TextStyle(fontWeight: FontWeight.w900))),
            title: Text('${_t(l['sku'])} · ${_n(l['unidades'])} UN', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            subtitle: Text('${_t(l['descripcion'])}\nLote ${_t(l['lote'])} · Vence ${_t(l['fecha_vencimiento_cl']).isEmpty ? 'S/F' : _t(l['fecha_vencimiento_cl'])}'
                '${alerta ? ' · ⚠ revisar' : ''}${_t(l['observacion']).isEmpty ? '' : '\n${_t(l['observacion'])}'}',
                style: const TextStyle(fontSize: 11.5)),
            isThreeLine: true,
            trailing: cerrada
                ? null
                : IconButton(icon: const Icon(Icons.delete_outline_rounded, color: Colors.red), onPressed: () => _quitarLinea(l)),
          ),
        );
      }),
      if (!cerrada && lineas.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
              onPressed: _guardando ? null : _cerrar,
              icon: const Icon(Icons.task_alt_rounded),
              label: const Text('CERRAR DEVOLUCIÓN', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ),
    ];
  }

  Widget _tarjetaDespachado(List<Map<String, dynamic>> lineas) {
    final devuelto = <String, int>{};
    for (final l in lineas) {
      devuelto[_t(l['sku']).toUpperCase()] = (devuelto[_t(l['sku']).toUpperCase()] ?? 0) + _n(l['unidades']);
    }
    return _caja(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('DESPACHADO EN LA OV', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF475569))),
        const SizedBox(height: 6),
        ..._despachado().map((d) {
          final sku = _t(d['sku']).toUpperCase();
          final dev = devuelto[sku] ?? devuelto[sku.split('-').first] ?? 0;
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              Expanded(
                child: Text('$sku · ${_t(d['descripcion'])}', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12)),
              ),
              Text('$dev / ${_n(d['despachado'])} UN',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold,
                      color: dev > _n(d['despachado']) ? Colors.red : const Color(0xFF0F172A))),
            ]),
          );
        }),
      ]),
    );
  }

  Widget _tarjetaProducto() {
    final prod = _prod;
    final desp = prod == null ? null : _despachadoDe(_t(prod['sku']));
    final lotes = desp == null ? <String>[] : _lotesDespachados(desp);
    return _caja(
      borde: const Color(0xFF93C5FD),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _titulo(Icons.qr_code_scanner_rounded, 'RECIBIR PRODUCTO'),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _txtCodigo,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.search,
              onSubmitted: _leerProducto,
              decoration: const InputDecoration(labelText: 'Código de barras o SKU', border: OutlineInputBorder(), isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 46,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8), foregroundColor: Colors.white),
              onPressed: () async {
                final c = await _escanear('Producto devuelto');
                if (c != null && c.trim().isNotEmpty) _leerProducto(c);
              },
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: const Text('ESCANEAR'),
            ),
          ),
        ]),
        if (prod != null) ...[
          const SizedBox(height: 10),
          Text('${_t(prod['sku'])} · ${_t(prod['descripcion'])}', style: const TextStyle(fontWeight: FontWeight.w900)),
          if (desp == null && _despachado().isNotEmpty)
            const Text('⚠ Este SKU no venía en la OV: revise que sea el producto correcto.',
                style: TextStyle(fontSize: 12, color: Color(0xFFC2410C), fontWeight: FontWeight.bold)),
          if (desp != null)
            Text('Despachado: ${_n(desp['despachado'])} UN · lotes ${lotes.isEmpty ? '-' : lotes.join(', ')}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _txtLote,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Lote', border: OutlineInputBorder(), isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _txtVenc,
                keyboardType: TextInputType.datetime,
                decoration: const InputDecoration(labelText: 'Vence (DD-MM-AAAA)', border: OutlineInputBorder(), isDense: true),
              ),
            ),
          ]),
          if (lotes.length > 1)
            Wrap(spacing: 6, children: lotes.map((x) => ActionChip(label: Text(x), onPressed: () => setState(() => _txtLote.text = x))).toList()),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _txtCajas,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Cajas cerradas', border: OutlineInputBorder(), isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _txtSueltas,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Unidades sueltas', border: OutlineInputBorder(), isDense: true),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          const Text('CHECKLIST DE INSPECCIÓN', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF475569))),
          SwitchListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: const Text('Empaque en buen estado (caja, film, etiqueta)'),
            value: _okEmpaque, onChanged: (v) => _cambiarCheck(() => _okEmpaque = v),
          ),
          SwitchListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: const Text('Sello o precinto intacto'),
            value: _okSello, onChanged: (v) => _cambiarCheck(() => _okSello = v),
          ),
          SwitchListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: const Text('Vencimiento vigente y legible'),
            value: _okVenc, onChanged: (v) => _cambiarCheck(() => _okVenc = v),
          ),
          SwitchListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: const Text('Producto sin daño (no roto, mojado ni abierto)'),
            value: _okProducto, onChanged: (v) => _cambiarCheck(() => _okProducto = v),
          ),
          const SizedBox(height: 6),
          const Text('CLASE', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF475569))),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in const [['A', 'A · Óptimo (a stock)'], ['B', 'B · Reacondicionar'], ['C', 'C · Merma']])
              ChoiceChip(
                label: Text(c[1], style: TextStyle(color: _clase == c[0] ? Colors.white : const Color(0xFF0F172A), fontWeight: FontWeight.w700)),
                selected: _clase == c[0],
                selectedColor: _colorClase(c[0]),
                onSelected: (_) {
                  if (c[0] == 'A' && _claseSugerida() != 'A') {
                    widget.notificar('Con un punto del checklist malo no puede ser A.', color: _color);
                    return;
                  }
                  setState(() { _clase = c[0]; _claseManual = true; });
                },
              ),
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: _txtObsLinea,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: _clase == 'C' ? 'Qué tiene el producto (obligatorio)' : 'Observación (opcional)',
              border: const OutlineInputBorder(), isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            TextButton(onPressed: () => setState(_limpiarProducto), child: const Text('CANCELAR')),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: _colorClase(_clase), foregroundColor: Colors.white),
                  onPressed: _guardando ? null : _guardarLinea,
                  icon: const Icon(Icons.save_rounded),
                  label: Text(_guardando ? 'GUARDANDO...' : 'GUARDAR (CLASE $_clase)', style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ]),
        ],
      ]),
    );
  }

  Widget _tarjetaTareas(Map<String, dynamic> dev) {
    final tareas = _lista(dev['tareas']);
    String texto(Map<String, dynamic> t) {
      final c = _t(t['clase']);
      final un = '${_n(t['unidades'])} UN (${_n(t['skus'])} SKU)';
      if (c == 'A') return 'A · $un aptas en ${_t(t['ubicacion'])}. Ubíquelas con ALMACENAMIENTO (LPN ${_t(t['lpn'])}) o MOVER A PICKING.';
      if (c == 'B') {
        return _t(t['lpn']).endsWith('-R')
            ? 'B · $un reacondicionadas y liberadas: ubíquelas con ALMACENAMIENTO (LPN ${_t(t['lpn'])}).'
            : 'B · $un: llévelas a ${_t(t['ubicacion'])} (LPN ${_t(t['lpn'])}). Se liberan desde el PC al reacondicionar.';
      }
      return 'C · $un: llévelas a la jaula de merma (${_t(t['ubicacion'])}, LPN ${_t(t['lpn'])}).';
    }

    return _caja(
      fondo: const Color(0xFFECFDF5),
      borde: const Color(0xFFA7F3D0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('TAREAS DE DISPOSICIÓN', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF065F46))),
        const SizedBox(height: 6),
        ...tareas.map((t) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(radius: 12, backgroundColor: _colorClase(_t(t['clase'])), foregroundColor: Colors.white,
                    child: Text(_t(t['clase']), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                const SizedBox(width: 8),
                Expanded(child: Text(texto(t), style: const TextStyle(fontSize: 12.5))),
              ]),
            )),
        const Text('Facturación recibe el aviso por correo para la nota de crédito.',
            style: TextStyle(fontSize: 11, color: Color(0xFF475569))),
      ]),
    );
  }
}
