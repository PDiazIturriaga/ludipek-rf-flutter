// Módulo 22 · Productos nuevos (Perú, script 128).
// Agregar a la maestra los productos que no están, escaneando:
//   1. Se escanea el código del empaque. Si ya está en la maestra, dice de qué SKU y empaque es.
//   2. Si no está: se indica si lo escaneado es la UNIDAD, un DISPLAY o una CAJA (con sus unidades)
//      y a qué SKU corresponde (escaneando/escribiendo el SKU o eligiéndolo de la lista de faltantes).
//   3. Se guarda con wms_maestra_agregar_empaque: valida el código, deja registro y lo copia a la
//      maestra del inventario Perú para que se pueda contar de inmediato.
// Abajo está la lista de productos de Perú que faltan en la maestra (alta completa con un toque).
part of '../main.dart';

class _ProductosNuevosPeru extends StatefulWidget {
  final void Function(String texto, {Color color}) notificar;
  final String Function(Object e) mensajeError;
  const _ProductosNuevosPeru({required this.notificar, required this.mensajeError});
  @override
  State<_ProductosNuevosPeru> createState() => _ProductosNuevosPeruState();
}

class _ProductosNuevosPeruState extends State<_ProductosNuevosPeru> {
  static const _morado = Color(0xFF7C3AED);
  final _txtCodigo = TextEditingController();
  final _txtSku = TextEditingController();
  final _txtUnidades = TextEditingController();
  final _txtDesc = TextEditingController();
  final _txtMarca = TextEditingController();
  final _txtFiltro = TextEditingController();
  final _ficha = _FichaProducto();   // script 144: ficha completa del producto

  bool _buscando = false, _guardando = false, _cargandoLista = false;
  String _codigo = '';
  Map<String, dynamic>? _existente; // el código escaneado ya está en la maestra
  String _empaque = '';              // UNIDAD / DISPLAY / CAJA
  Map<String, dynamic>? _skuInfo;    // SKU elegido: existe en maestra / está en la lista / es nuevo
  bool _skuNuevo = false;
  String _aviso = '';
  List<Map<String, dynamic>> _faltantes = [];

  String _t(dynamic v) => (v ?? '').toString().trim();
  String _usuario() => (usuarioActivo?['usuario'] ?? 'APP_RF').toString();

  @override
  void initState() {
    super.initState();
    _cargarLista();
  }

  @override
  void dispose() {
    for (final c in [_txtCodigo, _txtSku, _txtUnidades, _txtDesc, _txtMarca, _txtFiltro]) {
      c.dispose();
    }
    _ficha.dispose();
    super.dispose();
  }

  String _error(Object e) {
    final m = e is PostgrestException ? e.message : e.toString();
    if (m.contains('Could not find') || m.contains('find the function')) return 'Falta ejecutar el script 128 en Supabase.';
    return m.replaceFirst('WMS: ', '');
  }

  Future<void> _cargarLista() async {
    setState(() => _cargandoLista = true);
    try {
      final dynamic res = await supabase.rpc('wms_maestra_revision_pendientes', params: {'p_bodega': bodegaActiva});
      final lista = <Map<String, dynamic>>[];
      if (res is List) {
        for (final r in res) {
          if (r is Map && _t(r['tipo']) == 'FALTA_EN_MAESTRA') lista.add(Map<String, dynamic>.from(r));
        }
      }
      if (mounted) setState(() => _faltantes = lista);
    } catch (e) {
      if (mounted) widget.notificar(_error(e), color: Colors.red);
    } finally {
      if (mounted) setState(() => _cargandoLista = false);
    }
  }

  void _limpiar() {
    setState(() {
      _codigo = '';
      _existente = null;
      _empaque = '';
      _skuInfo = null;
      _skuNuevo = false;
      _aviso = '';
      for (final c in [_txtCodigo, _txtSku, _txtUnidades, _txtDesc, _txtMarca]) {
        c.clear();
      }
      _ficha.limpiar();
    });
  }

  /// Ficha del SKU elegido: la de la maestra si ya existe; si no, el nombre y la marca de NetSuite (lista).
  Future<void> _prellenarFicha() async {
    final info = _skuInfo;
    if (info == null) {
      setState(() => _ficha.prellenar());
      return;
    }
    if (info['origen'] == 'MAESTRA') {
      try {
        final dynamic r = await supabase.rpc('wms_maestra_ficha', params: {'p_sku': _t(info['sku'])});
        final m = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
        if (!mounted) return;
        setState(() => _ficha.prellenar(descripcion: _t(m['descripcion']), marcaTxt: _t(m['marca']),
            esFarmacia: m['es_farmacia'] as bool?, requiereVenc: m['requiere_vencimiento'] as bool?,
            temp: m['temperatura']?.toString(), empaques: m['empaques'] as List?));
        return;
      } catch (_) {}
    }
    if (mounted) setState(() => _ficha.prellenar(descripcion: _t(info['descripcion']), marcaTxt: _t(info['marca'])));
  }

  Future<String?> _escanear(String titulo) =>
      showDialog<String>(context: context, builder: (_) => _DialogoEscanerVivo(titulo: titulo));

  // ---------- 1. Código del empaque ----------
  Future<void> _leerCodigo(String valor) async {
    // QR / DataMatrix GS1: en la maestra se guarda solo el código del producto (GTIN), nunca el lote ni la fecha
    final gs1 = leerCodigoProducto(valor);
    final cod = gs1['codigo']!.trim().toUpperCase();
    if (cod.isEmpty) return;
    if (gs1['gs1'] == 'SI') {
      widget.notificar('QR GS1 leído: producto $cod'
          '${(gs1['lote'] ?? '').isNotEmpty ? ' · lote ${gs1['lote']}' : ''}'
          '${(gs1['vencimiento'] ?? '').isNotEmpty ? ' · vence ${gs1['vencimiento']}' : ''}', color: _morado);
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _buscando = true;
      _aviso = '';
      _existente = null;
      _codigo = cod;
      _txtCodigo.text = cod;
    });
    try {
      final dynamic res = await supabase.rpc('wms_maestra_identificar_codigo', params: {'p_codigo': cod});
      final m = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
      if (!mounted) return;
      setState(() => _existente = m['existe'] == true ? m : null);
    } catch (e) {
      if (mounted) setState(() => _aviso = _error(e));
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  // ---------- 2. SKU al que corresponde ----------
  Future<void> _leerSku(String valor) async {
    final sku = valor.trim().toUpperCase();
    if (sku.isEmpty) {
      setState(() {
        _skuInfo = null;
        _skuNuevo = false;
      });
      return;
    }
    _txtSku.text = sku;
    setState(() => _buscando = true);
    try {
      final dynamic res = await supabase.rpc('wms_maestra_identificar_codigo', params: {'p_codigo': sku});
      final m = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
      if (!mounted) return;
      if (m['existe'] == true) {
        setState(() {
          _skuInfo = {...m, 'origen': 'MAESTRA'};
          _skuNuevo = false;
          _txtSku.text = _t(m['sku']);
        });
      } else {
        final f = _faltantes.where((x) => _t(x['sku']).toUpperCase() == sku).toList();
        setState(() {
          _skuInfo = f.isNotEmpty ? {...f.first, 'origen': 'LISTA'} : null;
          _skuNuevo = f.isEmpty;
        });
      }
      await _prellenarFicha();
    } catch (e) {
      if (mounted) setState(() => _aviso = _error(e));
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  Future<void> _elegirDeLista() async {
    final elegido = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SelectorFaltante(items: _faltantes),
    );
    if (elegido == null || !mounted) return;
    setState(() {
      _txtSku.text = _t(elegido['sku']);
      _skuInfo = {...elegido, 'origen': 'LISTA'};
      _skuNuevo = false;
    });
    await _prellenarFicha();
  }

  // ---------- 3. Guardar ----------
  Future<void> _guardar() async {
    final uni = int.tryParse(_txtUnidades.text.trim()) ?? 0;
    String falta = '';
    if (_codigo.isEmpty) {
      falta = 'Escanee el código del empaque.';
    } else if (_empaque.isEmpty) {
      falta = 'Indique si lo escaneado es la unidad, un display o una caja.';
    } else if (_empaque != 'UNIDAD' && uni <= 1) {
      falta = 'Indique cuántas unidades trae ${_empaque == 'DISPLAY' ? 'el display' : 'la caja'}.';
    } else if (_txtSku.text.trim().isEmpty) {
      falta = 'Indique a qué SKU corresponde.';
    } else {
      falta = _ficha.validar() ?? '';
    }
    if (falta.isNotEmpty) {
      setState(() => _aviso = falta);
      return;
    }
    setState(() {
      _guardando = true;
      _aviso = '';
    });
    try {
      final dynamic res = await supabase.rpc('wms_maestra_agregar_empaque', params: {
        'p_codigo': _codigo,
        'p_empaque': _empaque,
        'p_unidades': _empaque == 'UNIDAD' ? 1 : uni,
        'p_sku': _txtSku.text.trim().toUpperCase(),
        'p_descripcion': _ficha.nombre.text.trim(),
        'p_marca': _ficha.marca.text.trim(),
        'p_pais': 'PE',
        'p_usuario': _usuario(),
      });
      if (!mounted) return;
      final skuGuardado = res is Map && _t(res['sku']).isNotEmpty ? _t(res['sku']) : _txtSku.text.trim().toUpperCase();
      // Ficha completa (nombre, marca, almacenamiento, farmacia, vencimiento, peso y medidas)
      final emp = _empaque == 'CAJA' ? 'CAJA_MASTER' : _empaque;
      try {
        await supabase.rpc('wms_maestra_completar_ficha',
            params: _ficha.parametros(skuGuardado, _usuario(), [MapEntry(emp, _empaque == 'UNIDAD' ? 1 : uni)]));
        widget.notificar('${res is Map ? _t(res['mensaje']) : 'Guardado.'} Ficha completa.', color: Colors.green);
      } catch (e) {
        widget.notificar('Empaque guardado, pero la ficha no: ${_error(e)}. Vuelva a escanear el código para completarla.',
            color: Colors.orange);
      }
      _limpiar();
      _cargarLista();
    } catch (e) {
      if (mounted) setState(() => _aviso = _error(e));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _abrirAlta(Map<String, dynamic> it) async {
    final msg = await Navigator.of(context).push<String>(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => _AltaFaltante(item: it)));
    if (msg != null && msg.isNotEmpty && mounted) {
      widget.notificar(msg, color: Colors.green);
      _cargarLista();
    }
  }

  // ---------- Pantalla ----------
  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _cargarLista,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
        children: [
          _tarjetaEscaneo(),
          if (_buscando) const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
          if (_existente != null) _tarjetaExistente(),
          if (_codigo.isNotEmpty && _existente == null && !_buscando) _formulario(),
          if (_aviso.isNotEmpty) _cajaAviso(_aviso),
          const SizedBox(height: 18),
          _seccionLista(),
        ],
      ),
    );
  }

  Widget _tarjetaEscaneo() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: const Color(0xFFF5F3FF), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFDDD6FE))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.add_box_rounded, color: _morado),
          SizedBox(width: 8),
          Expanded(child: Text('AGREGAR PRODUCTO A LA MAESTRA', style: TextStyle(fontWeight: FontWeight.w900, color: _morado))),
        ]),
        const SizedBox(height: 4),
        const Text('1. Escanee el código de barras de la unidad, del display o de la caja.',
            style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _txtCodigo,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                  labelText: 'Código de barras', border: OutlineInputBorder(), isDense: true, filled: true, fillColor: Colors.white),
              onSubmitted: _leerCodigo,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: _morado, foregroundColor: Colors.white),
              onPressed: () async {
                final c = await _escanear('Código del empaque');
                if (c != null && c.trim().isNotEmpty) _leerCodigo(c);
              },
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: const Text('ESCANEAR'),
            ),
          ),
        ]),
        if (_codigo.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(onPressed: _limpiar, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Empezar de nuevo')),
          ),
      ]),
    );
  }

  Widget _tarjetaExistente() {
    final e = _existente!;
    final emp = _t(e['empaque']).toUpperCase();
    final mult = _t(e['multiplo']);
    final empTxt = emp == 'UNIDAD' ? 'Unidad' : (emp == 'DISPLAY' ? 'Display de $mult u.' : 'Caja de $mult u.');
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: const Color(0xFFF0FDF4), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFF86EFAC))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A)),
          SizedBox(width: 8),
          Text('YA ESTÁ EN LA MAESTRA', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF166534))),
        ]),
        const SizedBox(height: 8),
        Text(_t(e['sku']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        Text(_t(e['descripcion']), style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 4),
        Text('$empTxt · ${_t(e['marca'])} · ${_t(e['codigo'])}', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
        const SizedBox(height: 6),
        const Text('No hay que hacer nada con este código. Escanee el siguiente.', style: TextStyle(fontSize: 12)),
      ]),
    );
  }

  Widget _botonEmpaque(String valor, String titulo, IconData icono) {
    final sel = _empaque == valor;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() {
            _empaque = valor;
            if (valor == 'UNIDAD') _txtUnidades.clear();
          }),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: sel ? _morado : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: sel ? _morado : const Color(0xFFCBD5E1), width: 1.5),
            ),
            child: Column(children: [
              Icon(icono, color: sel ? Colors.white : const Color(0xFF475569)),
              const SizedBox(height: 4),
              Text(titulo, style: TextStyle(fontWeight: FontWeight.w900, color: sel ? Colors.white : const Color(0xFF334155))),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _formulario() {
    final info = _skuInfo;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.new_releases_rounded, color: Color(0xFFD97706)),
          const SizedBox(width: 8),
          Expanded(
            child: Text('$_codigo no está en la maestra',
                style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF92400E))),
          ),
        ]),
        const SizedBox(height: 12),
        const Text('2. ¿Qué escaneó?', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Row(children: [
          _botonEmpaque('UNIDAD', 'UNIDAD', Icons.crop_square_rounded),
          _botonEmpaque('DISPLAY', 'DISPLAY', Icons.view_module_rounded),
          _botonEmpaque('CAJA', 'CAJA', Icons.inventory_2_rounded),
        ]),
        if (_empaque == 'DISPLAY' || _empaque == 'CAJA') ...[
          const SizedBox(height: 10),
          TextField(
            controller: _txtUnidades,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: _empaque == 'DISPLAY' ? 'Unidades que trae el display' : 'Unidades que trae la caja',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
        const SizedBox(height: 14),
        const Text('3. ¿De qué SKU es?', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _txtSku,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(labelText: 'SKU', border: OutlineInputBorder(), isDense: true),
              onSubmitted: _leerSku,
            ),
          ),
          IconButton(
            tooltip: 'Escanear SKU',
            icon: const Icon(Icons.qr_code_scanner_rounded, color: _morado),
            onPressed: () async {
              final c = await _escanear('SKU del producto');
              if (c != null && c.trim().isNotEmpty) _leerSku(c);
            },
          ),
          IconButton(
            tooltip: 'Elegir de la lista',
            icon: const Icon(Icons.list_alt_rounded, color: _morado),
            onPressed: _faltantes.isEmpty ? null : _elegirDeLista,
          ),
        ]),
        if (_txtSku.text.trim().isNotEmpty && info == null && !_skuNuevo)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: () => _leerSku(_txtSku.text), child: const Text('Buscar este SKU')),
          ),
        if (info != null) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(info['origen'] == 'MAESTRA' ? 'SKU ya existe: se le agrega este empaque' : 'SKU de la lista de faltantes: se crea en la maestra',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: _morado)),
              Text(_t(info['descripcion']), style: const TextStyle(fontWeight: FontWeight.w600)),
              if (_t(info['marca']).isNotEmpty) Text(_t(info['marca']), style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
            ]),
          ),
        ],
        if (_skuNuevo)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('SKU nuevo (no está en la maestra ni en la lista): complete la ficha.',
                style: TextStyle(fontSize: 12, color: Color(0xFF92400E), fontWeight: FontWeight.bold)),
          ),
        if (info != null || _skuNuevo)
          _ficha.seccion(alCambiar: () => setState(() {}), empaques: [
            MapEntry(_empaque == 'CAJA' ? 'CAJA_MASTER' : (_empaque.isEmpty ? 'UNIDAD' : _empaque),
                _empaque == 'DISPLAY' ? 'Display escaneado' : _empaque == 'CAJA' ? 'Caja escaneada' : 'Unidad escaneada'),
          ]),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
            onPressed: _guardando ? null : _guardar,
            icon: _guardando
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_rounded),
            label: const Text('GUARDAR EN LA MAESTRA', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
      ]),
    );
  }

  Widget _cajaAviso(String texto) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFCA5A5))),
        child: Row(children: [
          const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(child: Text(texto, style: const TextStyle(color: Color(0xFF991B1B), fontWeight: FontWeight.w600))),
        ]),
      );

  Widget _seccionLista() {
    final f = _txtFiltro.text.trim().toUpperCase();
    final lista = f.isEmpty
        ? _faltantes
        : _faltantes
            .where((x) => '${_t(x['sku'])} ${_t(x['descripcion'])} ${_t(x['marca'])}'.toUpperCase().contains(f))
            .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Text('FALTAN EN LA MAESTRA (${_faltantes.length})',
              style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF334155))),
        ),
        IconButton(onPressed: _cargandoLista ? null : _cargarLista, icon: const Icon(Icons.refresh_rounded)),
      ]),
      const Text('Productos de Perú del listado de faltantes. Toque uno para darlo de alta completo (unidad, display y caja).',
          style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
      const SizedBox(height: 8),
      TextField(
        controller: _txtFiltro,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search_rounded), hintText: 'Buscar SKU, descripción o marca', border: OutlineInputBorder(), isDense: true),
      ),
      const SizedBox(height: 8),
      if (_cargandoLista) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
      if (!_cargandoLista && _faltantes.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: Text('No hay productos pendientes.', style: TextStyle(color: Color(0xFF64748B)))),
        ),
      ...lista.map((it) => Card(
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.add_circle_outline_rounded, color: _morado),
              title: Text(_t(it['sku']), style: const TextStyle(fontWeight: FontWeight.w900)),
              subtitle: Text('${_t(it['descripcion'])}\n${_t(it['marca'])} · stock NS ${_t(it['stock_ns'])}',
                  maxLines: 3, overflow: TextOverflow.ellipsis),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _abrirAlta(it),
            ),
          )),
    ]);
  }
}

/// Lista para elegir a qué SKU de los faltantes corresponde lo escaneado.
class _SelectorFaltante extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  const _SelectorFaltante({required this.items});
  @override
  State<_SelectorFaltante> createState() => _SelectorFaltanteState();
}

class _SelectorFaltanteState extends State<_SelectorFaltante> {
  String _f = '';
  String _t(dynamic v) => (v ?? '').toString().trim();

  @override
  Widget build(BuildContext context) {
    final f = _f.toUpperCase();
    final lista = widget.items
        .where((x) => f.isEmpty || '${_t(x['sku'])} ${_t(x['descripcion'])} ${_t(x['marca'])}'.toUpperCase().contains(f))
        .toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.8,
          child: Column(children: [
            const SizedBox(height: 12),
            const Text('¿De qué producto es?', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                autofocus: false,
                onChanged: (v) => setState(() => _f = v.trim()),
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded), hintText: 'Buscar SKU, descripción o marca', border: OutlineInputBorder(), isDense: true),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: lista.length,
                itemBuilder: (_, i) {
                  final it = lista[i];
                  return ListTile(
                    dense: true,
                    title: Text(_t(it['sku']), style: const TextStyle(fontWeight: FontWeight.w900)),
                    subtitle: Text('${_t(it['descripcion'])} · ${_t(it['marca'])}', maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () => Navigator.pop(context, it),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
