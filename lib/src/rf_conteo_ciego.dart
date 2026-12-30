// Pantalla de conteo ciego: la MISMA para el inventario general (Santiago) y los inventarios de Perú y Concepción.
// Pantalla completa (el teclado no la tapa), en orden: 1) producto, 2) lote y vencimiento, 3) cantidad con −/+,
// LPN opcional al final y el total con AGREGAR fijos abajo. El sistema no muestra qué había en la ubicación.
// "+ OTRO LOTE" deja el lote en la lista de arriba y pide el siguiente sin salir (mismo producto y LPN).
part of '../main.dart';

/// Producto encontrado: sku, descripcion, caja (UN por caja), display (UN por display, 0 = no tiene), nuevo (fuera de la maestra).
typedef BuscarProductoConteo = Future<Map<String, dynamic>?> Function(String codigo);
/// Sugerencias mientras se escribe el producto: [{sku, descripcion}] (solo de la maestra, nunca del stock: el conteo sigue ciego).
typedef SugerirProductosConteo = Future<List<Map<String, dynamic>>> Function(String texto);

/// La pantalla devuelve {'lineas': [línea, …]}: una por lote (varios lotes del mismo producto o pallet sin salir).

class _PantallaConteoCiego extends StatefulWidget {
  final String ubicacion;
  final String subtitulo;
  final Color color;
  final bool pideLpn;
  final String etiquetaLpn;
  final String codigoInicial;
  /// "Otro lote": el mismo producto y el mismo LPN ya vienen escritos; solo se ingresa lote, vencimiento y cantidad.
  final String skuInicial;
  final String lpnInicial;
  /// Editar una línea ya ingresada (antes de guardar el conteo): viene con todos sus datos escritos.
  final Map<String, dynamic>? lineaInicial;
  final SugerirProductosConteo? sugerirProductos;
  final BuscarProductoConteo buscarProducto;
  /// true si ESA misma combinación LPN + SKU + lote ya está contada (un pallet puede traer varios lotes o SKU).
  final bool Function(String lpn, String sku, String lote) lpnRepetido;
  final Future<void> Function(TextEditingController campo, String titulo) escanear;

  const _PantallaConteoCiego({
    required this.ubicacion,
    required this.subtitulo,
    required this.buscarProducto,
    required this.escanear,
    this.color = const Color(0xFF1D4ED8),
    this.pideLpn = false,
    this.etiquetaLpn = 'LPN (si tiene)',
    this.codigoInicial = '',
    this.skuInicial = '',
    this.lpnInicial = '',
    this.lineaInicial,
    this.sugerirProductos,
    this.lpnRepetido = _sinRepetidos,
  });

  static bool _sinRepetidos(String a, String b, String c) => false;

  @override
  State<_PantallaConteoCiego> createState() => _PantallaConteoCiegoState();
}

class _PantallaConteoCiegoState extends State<_PantallaConteoCiego> {
  final _txtLpn = TextEditingController();
  final _txtSku = TextEditingController();
  final _txtLote = TextEditingController();
  final _txtVenc = TextEditingController();
  final _txtCajas = TextEditingController();
  final _txtDisp = TextEditingController();
  final _txtUn = TextEditingController();
  final _focoSku = FocusNode();
  final _focoLote = FocusNode();
  final _focoCant = FocusNode();

  Map<String, dynamic>? _prod;
  bool _buscando = false;
  String _aviso = '';
  // Lotes ya agregados en esta misma pantalla (2, 3 o 4 lotes del mismo producto o pallet)
  final List<Map<String, dynamic>> _lotesAgregados = [];
  List<Map<String, dynamic>> _sugerencias = [];
  Timer? _debounceSug;
  String _ultimaSugerida = '';
  String _buscandoValor = '';

  int get _caja => ((_prod?['caja'] as num?) ?? 1).toInt() < 1 ? 1 : ((_prod?['caja'] as num?) ?? 1).toInt();
  int get _display => ((_prod?['display'] as num?) ?? 0).toInt();

  @override
  void initState() {
    super.initState();
    _focoSku.addListener(() {
      // Si escribe el SKU y pasa a otro campo sin presionar Enter, se busca igual. Se espera un momento:
      // si lo que hizo fue tocar una sugerencia, se busca esa (no lo que alcanzó a escribir, ej. "HYPO").
      if (_focoSku.hasFocus) return;
      Future.delayed(const Duration(milliseconds: 350), () {
        if (!mounted || _focoSku.hasFocus || _prod != null || _buscando) return;
        if (_sugerencias.isNotEmpty && _txtSku.text.trim().toUpperCase() == _ultimaSugerida) return;
        if (_txtSku.text.trim().isNotEmpty) _buscar(_txtSku.text);
      });
    });
    final c0 = widget.codigoInicial.trim().toUpperCase();
    final sku0 = widget.skuInicial.trim().toUpperCase();
    if (widget.lpnInicial.trim().isNotEmpty) _txtLpn.text = widget.lpnInicial.trim().toUpperCase();
    final li = widget.lineaInicial;
    if (li != null) {
      // Editar: todo lo que se había escrito vuelve a los campos
      _txtLpn.text = (li['lpn'] ?? '').toString();
      final skuEd = (li['sku'] ?? '').toString().toUpperCase();
      _txtSku.text = skuEd;
      final lote = (li['lote'] ?? '').toString();
      _txtLote.text = lote == 'S/L' ? '' : lote;
      _txtVenc.text = (li['vencimiento'] ?? '').toString();
      final cj = (li['cajas'] as num?)?.toInt() ?? 0;
      final su = (li['sueltas'] as num?)?.toInt() ?? 0;
      if (cj > 0) _txtCajas.text = '$cj';
      if (su > 0) _txtUn.text = '$su';
      if (skuEd.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _buscar(skuEd));
    } else if (sku0.isNotEmpty) {
      _txtSku.text = sku0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _buscar(sku0));   // al encontrarlo pasa directo al lote
    } else if (c0.isNotEmpty) {
      if (widget.pideLpn && (c0.startsWith('LPN') || c0.startsWith('SSCC'))) {
        _txtLpn.text = c0;
      } else {
        _txtSku.text = c0;
        WidgetsBinding.instance.addPostFrameCallback((_) => _buscar(c0));
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_txtLpn, _txtSku, _txtLote, _txtVenc, _txtCajas, _txtDisp, _txtUn]) {
      c.dispose();
    }
    _debounceSug?.cancel();
    _focoSku.dispose();
    _focoLote.dispose();
    _focoCant.dispose();
    super.dispose();
  }

  Future<void> _buscar(String raw) async {
    // QR / DataMatrix GS1: se busca por el GTIN y se completan solos el lote y el vencimiento
    final gs1 = leerCodigoProducto(raw);
    final v = gs1['codigo']!.trim().toUpperCase();
    if (gs1['gs1'] == 'SI') {
      _txtSku.text = v;
      if ((gs1['lote'] ?? '').isNotEmpty) _txtLote.text = gs1['lote']!;
      if ((gs1['vencimiento'] ?? '').isNotEmpty) _txtVenc.text = gs1['vencimiento']!;
    }
    if (v.isEmpty || (_prod != null && v == _prod!['sku'].toString().toUpperCase())) return;
    if (_buscando && v == _buscandoValor) return;
    _buscandoValor = v;   // la búsqueda más nueva manda: una anterior que llegue después se descarta
    setState(() {
      _buscando = true;
      _aviso = '';
    });
    Map<String, dynamic>? r;
    try {
      r = await widget.buscarProducto(v);
    } catch (e) {
      r = {'aviso': 'No se pudo buscar el producto: $e'};
    }
    if (!mounted || _buscandoValor != v) return;
    setState(() {
      _buscando = false;
      if (r != null && r['sku'] != null) {
        _prod = r;
        _txtSku.text = r['sku'].toString();
        _sugerencias = [];
      } else {
        _prod = null;
        _aviso = (r?['aviso'] ?? '').toString();
      }
    });
    if (_prod != null) {
      // con el QR GS1 el lote ya viene: se pasa directo a la cantidad
      (gs1['gs1'] == 'SI' && _txtLote.text.trim().isNotEmpty ? _focoCant : _focoLote).requestFocus();
    }
  }

  /// Mientras se escribe el producto: sugerencias de la maestra. Si lo escrito es exactamente un SKU,
  /// se busca solo (sin presionar Enter).
  void _alEscribirProducto(String v) {
    final q = v.trim().toUpperCase();
    if (_prod != null && q != _prod!['sku'].toString().toUpperCase()) setState(() => _prod = null);
    _debounceSug?.cancel();
    if (widget.sugerirProductos == null || _prod != null || q.length < 3) {
      if (_sugerencias.isNotEmpty) setState(() => _sugerencias = []);
      return;
    }
    _debounceSug = Timer(const Duration(milliseconds: 300), () async {
      List<Map<String, dynamic>> lista = [];
      try {
        lista = await widget.sugerirProductos!(q);
      } catch (_) {}
      if (!mounted || _txtSku.text.trim().toUpperCase() != q || _prod != null) return;
      setState(() {
        _sugerencias = lista.take(6).toList();
        _ultimaSugerida = q;
      });
      final exacto = lista.where((x) => (x['sku'] ?? '').toString().toUpperCase() == q).toList();
      if (exacto.isNotEmpty) _buscar(q);
    });
  }

  /// Fecha DD/MM/AAAA válida (vacía también vale: sin vencimiento).
  bool _fechaValida(String v) {
    final s = v.trim();
    if (s.isEmpty) return true;
    final p = s.split('/');
    if (p.length != 3) return false;
    final d = int.tryParse(p[0]), m = int.tryParse(p[1]), a = int.tryParse(p[2]);
    if (d == null || m == null || a == null || a < 2000 || a > 2100 || m < 1 || m > 12 || d < 1) return false;
    return d <= DateTime(a, m + 1, 0).day;
  }

  /// Valida lo escrito y arma la línea del lote actual (null = falta algo; el aviso queda en pantalla).
  Map<String, dynamic>? _lineaActual(int nCajas, int nDisp, int nUn, int total) {
    if (_buscando) return null;
    if (_prod == null) {
      if (_txtSku.text.trim().isNotEmpty) {
        _buscar(_txtSku.text);
      } else {
        setState(() => _aviso = 'Escanee o escriba el producto.');
      }
      return null;
    }
    if (!_fechaValida(_txtVenc.text)) {
      setState(() => _aviso = 'Revise el vencimiento: debe ser una fecha DD/MM/AAAA válida.');
      return null;
    }
    if (total <= 0) {
      setState(() => _aviso = 'Ingrese la cantidad.');
      return null;
    }
    final lpn = _txtLpn.text.trim().toUpperCase();
    final loteLinea = _txtLote.text.trim().isEmpty ? 'S/L' : _txtLote.text.trim().toUpperCase();
    final skuLinea = _prod!['sku'].toString();
    // Un pallet con varios lotes (o varios SKU) se cuenta con una línea por lote y el mismo LPN.
    // Solo se frena la línea repetida exacta (mismo LPN, SKU y lote).
    if (lpn.isNotEmpty && widget.lpnRepetido(lpn, skuLinea, loteLinea)) {
      setState(() => _aviso = '$lpn ya tiene $skuLinea lote $loteLinea en este conteo. '
          'Si hay más cantidad, borre esa línea y cuéntela de nuevo con el total.');
      return null;
    }
    if (_lotesAgregados.any((l) => (l['lpn'] ?? '') == lpn && l['sku'] == skuLinea && l['lote'] == loteLinea)) {
      setState(() => _aviso = 'El lote $loteLinea de $skuLinea ya está agregado arriba. Edítelo ahí si cambió la cantidad.');
      return null;
    }
    final partes = <String>[if (nCajas > 0) '$nCajas cj', if (nDisp > 0) '$nDisp display', if (nUn > 0) '$nUn UN'];
    return <String, dynamic>{
      'lpn': lpn.isEmpty ? null : lpn,
      'sku': _prod!['sku'].toString(),
      'descripcion': _prod!['descripcion']?.toString(),
      'nuevo': _prod!['nuevo'] == true,
      'lote': _txtLote.text.trim().isEmpty ? 'S/L' : _txtLote.text.trim().toUpperCase(),
      'vencimiento': _txtVenc.text.trim(),
      'caja': _caja,
      'cajas': nCajas,
      'sueltas': nDisp * _display + nUn,   // el servidor suma cajas × caja + sueltas
      'unidades': total,
      'detalle_cant': '${partes.join(' + ')} = $total UN',
      // para volver a editarla en esta misma pantalla
      '_display_n': nDisp, '_un_n': nUn, '_caja': _caja, '_display': _display,
      'descripcion_prod': _prod!['descripcion']?.toString(),
    };
  }

  void _limpiarLote() {
    _txtLote.clear();
    _txtVenc.clear();
    _txtCajas.clear();
    _txtDisp.clear();
    _txtUn.clear();
  }

  /// "+ OTRO LOTE": el lote escrito queda en la lista de arriba y se limpian lote, vencimiento y cantidad.
  /// El producto y el LPN siguen escritos: solo se ingresa el lote siguiente.
  void _otroLote(int nCajas, int nDisp, int nUn, int total) {
    final l = _lineaActual(nCajas, nDisp, nUn, total);
    if (l == null) return;
    setState(() {
      _lotesAgregados.add(l);
      _limpiarLote();
      _aviso = '';
    });
    _focoLote.requestFocus();
  }

  /// Volver a editar un lote de la lista de arriba (antes de AGREGAR).
  void _editarLoteAgregado(int i) {
    final l = _lotesAgregados[i];
    setState(() {
      _lotesAgregados.removeAt(i);
      final lote = (l['lote'] ?? '').toString();
      _txtLote.text = lote == 'S/L' ? '' : lote;
      _txtVenc.text = (l['vencimiento'] ?? '').toString();
      final cj = (l['cajas'] as num?)?.toInt() ?? 0;
      final dn = (l['_display_n'] as num?)?.toInt() ?? 0;
      final un = (l['_un_n'] as num?)?.toInt() ?? ((l['sueltas'] as num?)?.toInt() ?? 0);
      _txtCajas.text = cj > 0 ? '$cj' : '';
      _txtDisp.text = dn > 0 ? '$dn' : '';
      _txtUn.text = un > 0 ? '$un' : '';
      _aviso = '';
    });
    _focoCant.requestFocus();
  }

  /// AGREGAR: devuelve el lote escrito y los de la lista de arriba. Si los campos del lote quedaron vacíos
  /// y ya hay lotes arriba, devuelve solo esos.
  void _agregar(int nCajas, int nDisp, int nUn, int total) {
    final vacio = total <= 0 && _txtLote.text.trim().isEmpty && _txtVenc.text.trim().isEmpty;
    if (_lotesAgregados.isNotEmpty && vacio) {
      Navigator.pop(context, <String, dynamic>{'lineas': _lineasLimpias(_lotesAgregados)});
      return;
    }
    final l = _lineaActual(nCajas, nDisp, nUn, total);
    if (l == null) return;
    Navigator.pop(context, <String, dynamic>{'lineas': _lineasLimpias([..._lotesAgregados, l])});
  }

  List<Map<String, dynamic>> _lineasLimpias(List<Map<String, dynamic>> ls) =>
      ls.map((l) => Map<String, dynamic>.from(l)..removeWhere((k, _) => k.startsWith('_') || k == 'descripcion_prod')).toList();

  InputDecoration _deco(String label, {String? hint, Widget? prefix, Widget? suffix, String? error}) => InputDecoration(
        labelText: label,
        hintText: hint,
        errorText: error,
        prefixIcon: prefix,
        suffixIcon: suffix,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  Widget _titulo(String texto) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(texto, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF64748B), letterSpacing: .6)),
      );

  // Fila de cantidad: etiqueta a la izquierda, [−] número [+] a la derecha (se usa con una mano)
  Widget _filaCantidad(String etiqueta, String detalle, TextEditingController c, {FocusNode? foco, bool ultimo = false}) {
    void sumar(int d) {
      final n = (int.tryParse(c.text.trim()) ?? 0) + d;
      setState(() => c.text = n <= 0 ? '' : '$n');
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(etiqueta, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            Text(detalle, style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
          ]),
        ),
        IconButton.filledTonal(onPressed: () => sumar(-1), icon: const Icon(Icons.remove_rounded)),
        SizedBox(
          width: 72,
          child: TextField(
            controller: c,
            focusNode: foco,
            keyboardType: TextInputType.number,
            textInputAction: ultimo ? TextInputAction.done : TextInputAction.next,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            decoration: const InputDecoration(hintText: '0', isDense: true, border: InputBorder.none),
            onChanged: (_) => setState(() {}),
          ),
        ),
        IconButton.filledTonal(onPressed: () => sumar(1), icon: const Icon(Icons.add_rounded)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final caja = _caja, display = _display;
    final nCajas = caja > 1 ? (int.tryParse(_txtCajas.text.trim()) ?? 0) : 0;
    final nDisp = display > 0 ? (int.tryParse(_txtDisp.text.trim()) ?? 0) : 0;
    final nUn = int.tryParse(_txtUn.text.trim()) ?? 0;
    final total = nCajas * caja + nDisp * display + nUn;
    final vencMal = !_fechaValida(_txtVenc.text);
    final nuevo = _prod?['nuevo'] == true;
    final color = widget.color;

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Contar en ${widget.ubicacion}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          Text(widget.subtitulo, style: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8))),
        ]),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            _titulo('1 · PRODUCTO'),
            TextField(
              controller: _txtSku,
              focusNode: _focoSku,
              autofocus: widget.codigoInicial.trim().isEmpty,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [UpperCaseTextFormatter()],
              textInputAction: TextInputAction.search,
              decoration: _deco('SKU, código de barras o descripción *',
                  prefix: const Icon(Icons.qr_code_scanner_rounded),
                  suffix: IconButton(
                    tooltip: 'Escanear',
                    icon: Icon(Icons.camera_alt_outlined, color: color),
                    onPressed: () async {
                      await widget.escanear(_txtSku, 'Escanear producto');
                      await _buscar(_txtSku.text);
                    },
                  )),
              onChanged: _alEscribirProducto,
              onSubmitted: _buscar,
            ),
            if (_prod == null && _sugerencias.isNotEmpty && _txtSku.text.trim().toUpperCase() == _ultimaSugerida)
              Container(
                margin: const EdgeInsets.only(top: 4),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFCBD5E1))),
                child: Column(children: [
                  for (final sg in _sugerencias)
                    ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      leading: const Icon(Icons.inventory_2_outlined, size: 18),
                      title: Text('${sg['sku']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                      subtitle: Text('${sg['descripcion'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5)),
                      onTap: () {
                        final sku = (sg['sku'] ?? '').toString().toUpperCase();
                        _debounceSug?.cancel();
                        setState(() {
                          _txtSku.text = sku;
                          _sugerencias = [];
                        });
                        _buscar(sku);
                      },
                    ),
                ]),
              ),
            if (_buscando) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator()),
            if (_prod != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: nuevo ? const Color(0xFFFFF7ED) : const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: nuevo ? const Color(0xFFFDBA74) : const Color(0xFF6EE7B7))),
                child: Row(children: [
                  Icon(nuevo ? Icons.new_releases_outlined : Icons.check_circle_rounded,
                      color: nuevo ? const Color(0xFFC2410C) : const Color(0xFF047857)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${_prod!['sku']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                      Text('${_prod!['descripcion'] ?? ''}', style: const TextStyle(fontSize: 12)),
                      const SizedBox(height: 2),
                      Text(caja > 1
                              ? 'Caja = $caja UN${display > 0 ? ' · Display = $display UN' : ''}'
                              : (display > 0 ? 'Display = $display UN' : 'Se cuenta por unidades'),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                              color: nuevo ? const Color(0xFFC2410C) : const Color(0xFF047857))),
                    ]),
                  ),
                ]),
              ),
            if (_lotesAgregados.isNotEmpty) ...[
              _titulo('LOTES YA AGREGADOS (${_lotesAgregados.length}) · toque uno para corregirlo'),
              for (final e in _lotesAgregados.asMap().entries)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
                  decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFC7D2FE))),
                  child: Row(children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => _editarLoteAgregado(e.key),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${e.value['lpn'] != null ? '${e.value['lpn']} · ' : ''}${e.value['sku']} · Lote ${e.value['lote']}',
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                          Text('${(e.value['vencimiento'] ?? '').toString().isEmpty ? 'Sin vencimiento' : 'Vence ${e.value['vencimiento']}'}'
                              ' · ${e.value['detalle_cant']}',
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF3730A3), fontWeight: FontWeight.bold)),
                        ]),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Quitar este lote',
                      icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFFB91C1C)),
                      onPressed: () => setState(() => _lotesAgregados.removeAt(e.key)),
                    ),
                  ]),
                ),
            ],
            _titulo(_lotesAgregados.isEmpty ? '2 · LOTE Y VENCIMIENTO' : '2 · LOTE ${_lotesAgregados.length + 1} Y VENCIMIENTO'),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: TextField(
                  controller: _txtLote,
                  focusNode: _focoLote,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()],
                  textInputAction: TextInputAction.next,
                  decoration: _deco('Lote', hint: 'Vacío = S/L'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _txtVenc,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FechaInputFormatter()],
                  textInputAction: TextInputAction.next,
                  decoration: _deco('Vencimiento', hint: 'DD/MM/AAAA', error: vencMal ? 'Fecha no válida' : null),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _focoCant.requestFocus(),
                ),
              ),
            ]),
            _titulo('3 · CANTIDAD'),
            if (_prod == null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0))),
                child: const Row(children: [
                  Icon(Icons.info_outline_rounded, color: Color(0xFF64748B)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text('Primero indique el producto: así aparece cómo se cuenta (cajas, display o unidades).',
                        style: TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
                  ),
                ]),
              )
            else ...[
              if (caja > 1) _filaCantidad('Cajas', '× $caja UN', _txtCajas, foco: _focoCant),
              if (display > 0) _filaCantidad('Display', '× $display UN', _txtDisp, foco: caja > 1 ? null : _focoCant),
              _filaCantidad(caja > 1 || display > 0 ? 'Unidades sueltas' : 'Unidades', '× 1 UN', _txtUn,
                  foco: caja > 1 || display > 0 ? null : _focoCant, ultimo: true),
            ],
            if (widget.pideLpn) ...[
              _titulo('LPN (OPCIONAL)'),
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text('¿Pallet con varios lotes? Agregue una línea por lote con el mismo LPN.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
              ),
              TextField(
                controller: _txtLpn,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [UpperCaseTextFormatter()],
                decoration: _deco(widget.etiquetaLpn,
                    prefix: const Icon(Icons.qr_code_2_rounded),
                    suffix: IconButton(
                      tooltip: 'Escanear',
                      icon: Icon(Icons.camera_alt_outlined, color: color),
                      onPressed: () async {
                        await widget.escanear(_txtLpn, 'Escanear LPN');
                        if (mounted) setState(() {});
                      },
                    )),
              ),
            ],
          ],
        ),
      ),
      // Barra fija abajo: queda sobre el teclado y siempre muestra el total y los avisos
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_aviso.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  const Icon(Icons.error_outline_rounded, color: Color(0xFFB91C1C), size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text(_aviso, style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C), fontWeight: FontWeight.bold))),
                ]),
              ),
            Row(children: [
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_lotesAgregados.isEmpty ? 'TOTAL' : 'ESTE LOTE', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF64748B))),
                  Text('$total UN', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color)),
                  if (_lotesAgregados.isNotEmpty)
                    Text('+ ${_lotesAgregados.length} lote(s) = '
                        '${_lotesAgregados.fold<int>(total, (a, l) => a + ((l['unidades'] as num?) ?? 0).toInt())} UN',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF475569))),
                ]),
              ),
              // Otro lote del mismo producto (y del mismo pallet): agrega esta línea y abre la siguiente ya escrita
              SizedBox(
                height: 50,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: color, side: BorderSide(color: color, width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: _buscando ? null : () => _otroLote(nCajas, nDisp, nUn, total),
                  child: const Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('+ OTRO', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                    Text('LOTE', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(horizontal: 16)),
                  onPressed: _buscando ? null : () => _agregar(nCajas, nDisp, nUn, total),
                  icon: const Icon(Icons.add_task_rounded),
                  label: const Text('AGREGAR', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
