// Pantalla de conteo ciego: la MISMA para el inventario general (Santiago) y los inventarios de Perú y Concepción.
// Pantalla completa (el teclado no la tapa), en orden: 1) producto, 2) lote y vencimiento, 3) cantidad con −/+,
// LPN opcional al final y el total con AGREGAR fijos abajo. El sistema no muestra qué había en la ubicación.
part of '../main.dart';

/// Producto encontrado: sku, descripcion, caja (UN por caja), display (UN por display, 0 = no tiene), nuevo (fuera de la maestra).
typedef BuscarProductoConteo = Future<Map<String, dynamic>?> Function(String codigo);

class _PantallaConteoCiego extends StatefulWidget {
  final String ubicacion;
  final String subtitulo;
  final Color color;
  final bool pideLpn;
  final String etiquetaLpn;
  final String codigoInicial;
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

  int get _caja => ((_prod?['caja'] as num?) ?? 1).toInt() < 1 ? 1 : ((_prod?['caja'] as num?) ?? 1).toInt();
  int get _display => ((_prod?['display'] as num?) ?? 0).toInt();

  @override
  void initState() {
    super.initState();
    _focoSku.addListener(() {
      // Si escribe el SKU y pasa a otro campo sin presionar Enter, se busca igual
      if (!_focoSku.hasFocus && _prod == null && _txtSku.text.trim().isNotEmpty) _buscar(_txtSku.text);
    });
    final c0 = widget.codigoInicial.trim().toUpperCase();
    if (c0.isNotEmpty) {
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
    if (v.isEmpty || _buscando || (_prod != null && v == _prod!['sku'].toString().toUpperCase())) return;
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
    if (!mounted) return;
    setState(() {
      _buscando = false;
      if (r != null && r['sku'] != null) {
        _prod = r;
        _txtSku.text = r['sku'].toString();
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

  void _agregar(int nCajas, int nDisp, int nUn, int total) {
    if (_buscando) return;
    if (_prod == null) {
      if (_txtSku.text.trim().isNotEmpty) {
        _buscar(_txtSku.text);
      } else {
        setState(() => _aviso = 'Escanee o escriba el producto.');
      }
      return;
    }
    if (!_fechaValida(_txtVenc.text)) {
      setState(() => _aviso = 'Revise el vencimiento: debe ser una fecha DD/MM/AAAA válida.');
      return;
    }
    if (total <= 0) {
      setState(() => _aviso = 'Ingrese la cantidad.');
      return;
    }
    final lpn = _txtLpn.text.trim().toUpperCase();
    final loteLinea = _txtLote.text.trim().isEmpty ? 'S/L' : _txtLote.text.trim().toUpperCase();
    final skuLinea = _prod!['sku'].toString();
    // Un pallet con varios lotes (o varios SKU) se cuenta con una línea por lote y el mismo LPN.
    // Solo se frena la línea repetida exacta (mismo LPN, SKU y lote).
    if (lpn.isNotEmpty && widget.lpnRepetido(lpn, skuLinea, loteLinea)) {
      setState(() => _aviso = '$lpn ya tiene $skuLinea lote $loteLinea en este conteo. '
          'Si hay más cantidad, borre esa línea y cuéntela de nuevo con el total.');
      return;
    }
    final partes = <String>[if (nCajas > 0) '$nCajas cj', if (nDisp > 0) '$nDisp display', if (nUn > 0) '$nUn UN'];
    Navigator.pop(context, <String, dynamic>{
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
    });
  }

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
              onChanged: (v) {
                if (_prod != null && v.trim().toUpperCase() != _prod!['sku'].toString().toUpperCase()) {
                  setState(() => _prod = null);
                }
              },
              onSubmitted: _buscar,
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
            _titulo('2 · LOTE Y VENCIMIENTO'),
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
                  const Text('TOTAL', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF64748B))),
                  Text('$total UN', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color)),
                ]),
              ),
              SizedBox(
                height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(horizontal: 22)),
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
