// Módulo 21: Etiquetas LPN (script 122).
// Si a un pallet le falta la etiqueta: se escanea o escribe el LPN, o la ubicación y se elige el pallet.
// La etiqueta 15x10 sale con lo que el pallet tiene hoy (SKU, lote, vencimiento, cajas, unidades) y la fecha de
// recepción, igual a la del PC. Se imprime al momento o queda en la lista (guardada en el servidor) para imprimir
// todo junto, en 15x10 o en hojas A4. Solo lee el stock: no cambia inventario ni kardex.
part of '../main.dart';

class _EtiquetasLpn extends StatefulWidget {
  final void Function(String texto, {Color color}) notificar;
  final String Function(Object e) mensajeError;
  const _EtiquetasLpn({required this.notificar, required this.mensajeError});
  @override
  State<_EtiquetasLpn> createState() => _EtiquetasLpnState();
}

class _EtiquetasLpnState extends State<_EtiquetasLpn> {
  static bool _imprimirAlAgregar = false;
  static bool _formatoA4 = false;

  final _txt = TextEditingController();
  bool _cargando = true;
  bool _trabajando = false;
  List<Map<String, dynamic>> _pendientes = [];
  final Set<int> _seleccion = {};
  String? _ubicacionBuscada;
  List<Map<String, dynamic>> _enUbicacion = [];

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _txt.dispose();
    super.dispose();
  }

  String _t(dynamic v) => (v ?? '').toString().trim();
  int _n(dynamic v) => (num.tryParse(_t(v)) ?? 0).round();
  String _usuario() => (usuarioActivo?['usuario'] ?? 'APP_RF').toString();

  List<Map<String, dynamic>> _lista(dynamic res) {
    final out = <Map<String, dynamic>>[];
    if (res is List) {
      for (final r in res) {
        if (r is Map) out.add(Map<String, dynamic>.from(r));
      }
    }
    return out;
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      final res = await supabase.rpc('wms_etiquetas_lpn_pendientes', params: {'p_bodega': bodegaActiva});
      final lista = _lista(res);
      if (mounted) {
        setState(() {
          _pendientes = lista;
          _seleccion
            ..clear()
            ..addAll(lista.map((e) => _n(e['id'])));
          _cargando = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _cargando = false);
      widget.notificar('No se pudo leer la lista: ${widget.mensajeError(e)}', color: const Color(0xFFDC2626));
    }
  }

  bool _pareceLpn(String c) => c.startsWith('LPN') || c.startsWith('SSCC') || (c.startsWith('00') && c.length >= 18);

  Future<void> _procesar([String? valor]) async {
    final c = (valor ?? _txt.text).trim().toUpperCase();
    if (c.isEmpty || _trabajando) return;
    FocusScope.of(context).unfocus();
    if (_pareceLpn(c)) {
      await _agregar(c);
    } else {
      await _buscarUbicacion(c);
    }
    _txt.clear();
  }

  Future<void> _buscarUbicacion(String ubic) async {
    setState(() => _trabajando = true);
    try {
      final res = await supabase.rpc('wms_etiqueta_lpns_ubicacion', params: {'p_bodega': bodegaActiva, 'p_ubicacion': ubic});
      final lista = _lista(res);
      setState(() {
        _ubicacionBuscada = ubic;
        _enUbicacion = lista;
      });
      if (lista.isEmpty) {
        widget.notificar('En $ubic no hay pallets con LPN. Si es un LPN, escríbalo completo (LPN-…).',
            color: const Color(0xFFD97706));
      }
    } catch (e) {
      widget.notificar(widget.mensajeError(e), color: const Color(0xFFDC2626));
    } finally {
      if (mounted) setState(() => _trabajando = false);
    }
  }

  Future<void> _agregar(String lpn, {String? ubicacion}) async {
    setState(() => _trabajando = true);
    try {
      final res = await supabase.rpc('wms_etiqueta_lpn_agregar',
          params: {'p_bodega': bodegaActiva, 'p_lpn': lpn, 'p_ubicacion': ubicacion, 'p_usuario': _usuario()});
      final et = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
      HapticFeedback.mediumImpact();
      if (_imprimirAlAgregar && et.isNotEmpty) {
        await _imprimir([et]);
      } else {
        widget.notificar('$lpn agregado a la lista por imprimir.', color: const Color(0xFF047857));
      }
      await _cargar();
    } catch (e) {
      widget.notificar(widget.mensajeError(e), color: const Color(0xFFDC2626));
    } finally {
      if (mounted) setState(() => _trabajando = false);
    }
  }

  Future<void> _imprimir(List<Map<String, dynamic>> etiquetas) async {
    if (etiquetas.isEmpty) return;
    try {
      final bytes = await construirPdfEtiquetasLpn(etiquetas, a4: _formatoA4);
      await Printing.layoutPdf(
        onLayout: (PdfPageFormat format) async => bytes,
        name: etiquetas.length == 1 ? 'Etiqueta_${_t(etiquetas.first['lpn'])}.pdf' : 'Etiquetas_LPN_${etiquetas.length}.pdf',
      );
    } catch (e) {
      widget.notificar('No se pudo generar la etiqueta: ${widget.mensajeError(e)}', color: const Color(0xFFDC2626));
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Salieron bien las etiquetas?', style: TextStyle(fontWeight: FontWeight.w900)),
        content: Text('${etiquetas.length} etiqueta(s). Si salieron bien, se sacan de la lista por imprimir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('NO, DEJARLAS')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('SÍ, IMPRESAS')),
        ],
      ),
    );
    if (ok == true) {
      final ids = etiquetas.map((e) => _n(e['id'])).where((i) => i > 0).toList();
      if (ids.isNotEmpty) {
        try {
          await supabase.rpc('wms_etiquetas_lpn_marcar', params: {
            'p_ids': ids, 'p_estado': 'IMPRESA', 'p_usuario': _usuario(), 'p_via': _formatoA4 ? 'A4' : '15x10'});
        } catch (e) {
          widget.notificar(widget.mensajeError(e), color: const Color(0xFFDC2626));
        }
      }
      await _cargar();
    }
  }

  Future<void> _quitar(Map<String, dynamic> e) async {
    try {
      await supabase.rpc('wms_etiquetas_lpn_marcar',
          params: {'p_ids': [_n(e['id'])], 'p_estado': 'ANULADA', 'p_usuario': _usuario(), 'p_via': 'QUITADA'});
      await _cargar();
    } catch (ex) {
      widget.notificar(widget.mensajeError(ex), color: const Color(0xFFDC2626));
    }
  }

  String _resumen(Map<String, dynamic> e) {
    final lineas = (e['lineas'] as List?) ?? const [];
    if (lineas.isEmpty) return 'Sin stock';
    if (lineas.length == 1) {
      final l = Map<String, dynamic>.from(lineas.first as Map);
      return '${_t(l['sku'])} · lote ${_t(l['lote'])} · ${_n(l['cajas'])} cj / ${_n(l['unidades_totales'])} UN';
    }
    final skus = lineas.map((l) => _t((l as Map)['sku'])).toSet();
    return 'Mixto: ${skus.join(', ')} · ${lineas.length} líneas';
  }

  @override
  Widget build(BuildContext context) {
    final seleccionadas = _pendientes.where((e) => _seleccion.contains(_n(e['id']))).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 86),
      children: [
        _TarjetaMovil(
          borderColor: const Color(0xFF93C5FD),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Icon(Icons.print_rounded, color: Color(0xFF1D4ED8)),
              SizedBox(width: 6),
              Expanded(child: Text('ETIQUETAS LPN', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14))),
            ]),
            const SizedBox(height: 4),
            const Text('¿A un pallet le falta la etiqueta? Escanee o escriba el LPN, o la ubicación para ver sus pallets.',
                style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
            const SizedBox(height: 10),
            TextField(
              controller: _txt,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [UpperCaseTextFormatter()],
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _procesar(),
              decoration: InputDecoration(
                labelText: 'LPN o ubicación',
                hintText: 'LPN-101815 o C-10-03',
                prefixIcon: const Icon(Icons.qr_code_2_rounded),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: () async {
                    final c = await showDialog<String>(
                        context: context, builder: (_) => const _DialogoEscanerVivo(titulo: 'Escanear LPN o ubicación'));
                    if (c != null && c.trim().isNotEmpty) await _procesar(c);
                  },
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8), foregroundColor: Colors.white),
                onPressed: _trabajando ? null : () => _procesar(),
                icon: _trabajando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.search_rounded),
                label: const Text('BUSCAR / AGREGAR', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Imprimir al agregar (una por una)', style: TextStyle(fontSize: 12.5)),
              subtitle: const Text('Apagado: se van guardando en la lista para imprimir todo junto.', style: TextStyle(fontSize: 11)),
              value: _imprimirAlAgregar,
              onChanged: (v) => setState(() => _imprimirAlAgregar = v),
            ),
            Wrap(spacing: 6, children: [
              ChoiceChip(label: const Text('Etiqueta 15x10'), selected: !_formatoA4, onSelected: (_) => setState(() => _formatoA4 = false)),
              ChoiceChip(label: const Text('Hoja A4'), selected: _formatoA4, onSelected: (_) => setState(() => _formatoA4 = true)),
            ]),
          ]),
        ),
        if (_ubicacionBuscada != null && _enUbicacion.isNotEmpty) ...[
          const SizedBox(height: 10),
          _TarjetaMovil(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('PALLETS EN $_ubicacionBuscada', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _ubicacionBuscada = null)),
              ]),
              ..._enUbicacion.map((p) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(_t(p['lpn']), style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${_t(p['skus'])} · ${_n(p['cajas'])} cj / ${_n(p['unidades'])} UN'),
                    trailing: OutlinedButton(
                      onPressed: _trabajando ? null : () => _agregar(_t(p['lpn']), ubicacion: _t(p['ubicacion'])),
                      child: const Text('AGREGAR'),
                    ),
                  )),
              if (_enUbicacion.length > 1)
                TextButton.icon(
                  onPressed: _trabajando
                      ? null
                      : () async {
                          for (final p in List<Map<String, dynamic>>.from(_enUbicacion)) {
                            await _agregar(_t(p['lpn']), ubicacion: _t(p['ubicacion']));
                          }
                        },
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: Text('AGREGAR LOS ${_enUbicacion.length}'),
                ),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        _TarjetaMovil(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('POR IMPRIMIR (${_pendientes.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
              IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.refresh), onPressed: _cargando ? null : _cargar),
            ]),
            if (_cargando)
              const LinearProgressIndicator()
            else if (_pendientes.isEmpty)
              const Text('No hay etiquetas pendientes. La lista se guarda en el servidor: se ve en cualquier celular de la bodega.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)))
            else ...[
              ..._pendientes.map((e) {
                final id = _n(e['id']);
                return CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _seleccion.contains(id),
                  onChanged: (v) => setState(() => v == true ? _seleccion.add(id) : _seleccion.remove(id)),
                  title: Text('${_t(e['lpn'])}  ·  ${_t(e['ubicacion'])}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${_resumen(e)} · por ${_t(e['agregado_por'])}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  secondary: IconButton(
                    tooltip: 'Quitar de la lista',
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => _quitar(e),
                  ),
                );
              }),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
                  onPressed: seleccionadas.isEmpty ? null : () => _imprimir(seleccionadas),
                  icon: const Icon(Icons.print_rounded),
                  label: Text('IMPRIMIR ${seleccionadas.length} (${_formatoA4 ? 'HOJAS A4' : '15x10'})',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ]),
        ),
      ],
    );
  }
}

// =====================================================================
// PDF: etiqueta de LPN 15x10, igual a la del PC (o la misma etiqueta agrandada en una hoja A4)
// =====================================================================
Future<Uint8List> construirPdfEtiquetasLpn(List<Map<String, dynamic>> etiquetas, {bool a4 = false}) async {
  final doc = pw.Document();
  const mm = PdfPageFormat.mm;
  const formato15x10 = PdfPageFormat(150 * mm, 100 * mm);
  String t(dynamic v) => (v ?? '').toString().trim();
  int n(dynamic v) => (num.tryParse(t(v)) ?? 0).round();
  String fecha(dynamic v) {
    final d = DateTime.tryParse(t(v))?.toLocal();
    return d == null ? '' : DateFormat('dd-MM-yyyy HH:mm').format(d);
  }

  pw.Widget caja(String titulo, String valor, double alto, double tam) => pw.Container(
        height: alto,
        decoration: pw.BoxDecoration(border: pw.Border.all(width: 1.1)),
        alignment: pw.Alignment.center,
        child: pw.Column(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
          if (titulo.isNotEmpty) pw.Text(titulo, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
          pw.Text(valor, style: pw.TextStyle(fontSize: tam, fontWeight: pw.FontWeight.bold)),
        ]),
      );

  pw.Widget etiqueta(Map<String, dynamic> e) {
    final lpn = t(e['lpn']).isEmpty ? 'S/LPN' : t(e['lpn']).toUpperCase();
    final lineas = ((e['lineas'] as List?) ?? const []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
    final fRec = fecha(e['fecha_recepcion']);
    final tamLpn = lpn.length <= 12 ? 46.0 : (lpn.length <= 15 ? 38.0 : 30.0);
    final skus = lineas.map((l) => t(l['sku']).toUpperCase()).toSet();

    pw.Widget cuerpo;
    if (lineas.length == 1) {
      final l = lineas.first;
      final sku = t(l['sku']).toUpperCase();
      final lote = t(l['lote']);
      cuerpo = pw.Column(children: [
        pw.SizedBox(height: 1.5 * mm),
        pw.Text('SKU: $sku', style: pw.TextStyle(fontSize: sku.length <= 12 ? 38 : 30, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 1.5 * mm),
        pw.Row(children: [
          pw.Expanded(child: caja('CAJAS', '${n(l['cajas'])}', 21 * mm, 36)),
          pw.SizedBox(width: 4 * mm),
          pw.Expanded(child: caja('TOTAL UNID (x${n(l['multiplo_aplicado'])})', '${n(l['unidades_totales'])}', 21 * mm, 36)),
        ]),
        pw.SizedBox(height: 2 * mm),
        caja('', 'LOTE: $lote', 13.5 * mm, lote.length <= 14 ? 28 : 22),
        pw.SizedBox(height: 2 * mm),
        caja('', 'VENC: ${t(l['fecha_vencimiento_cl'])}', 13 * mm, 24),
      ]);
    } else {
      final totCj = lineas.fold<int>(0, (s, l) => s + n(l['cajas']));
      final totUn = lineas.fold<int>(0, (s, l) => s + n(l['unidades_totales']));
      final titulo = skus.length == 1 ? 'SKU: ${skus.first}' : 'PALLET MIXTO (${skus.length} SKU)';
      final filas = lineas.take(4).toList();
      pw.Widget celda(String s, {bool cab = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 2),
          child: pw.Text(s, textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: cab ? 11 : 13, fontWeight: pw.FontWeight.bold)));
      cuerpo = pw.Column(children: [
        pw.SizedBox(height: 1 * mm),
        pw.Text(titulo, style: pw.TextStyle(fontSize: skus.length == 1 ? 34 : 24, fontWeight: pw.FontWeight.bold)),
        pw.Text('TOTAL: $totCj CJ / $totUn UN', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 1.5 * mm),
        pw.Table(
          border: pw.TableBorder.all(width: 1),
          columnWidths: {
            0: pw.FlexColumnWidth(skus.length == 1 ? 0.01 : 1.3),
            1: const pw.FlexColumnWidth(1.3),
            2: const pw.FlexColumnWidth(1.2),
            3: const pw.FlexColumnWidth(0.8),
            4: const pw.FlexColumnWidth(1),
          },
          children: [
            pw.TableRow(children: [
              celda(skus.length == 1 ? '' : 'SKU', cab: true), celda('LOTE', cab: true), celda('VENC.', cab: true),
              celda('CAJAS', cab: true), celda('UNIDADES', cab: true),
            ]),
            ...filas.map((l) => pw.TableRow(children: [
                  celda(skus.length == 1 ? '' : t(l['sku'])), celda(t(l['lote'])), celda(t(l['fecha_vencimiento_cl'])),
                  celda('${n(l['cajas'])}'), celda('${n(l['unidades_totales'])}'),
                ])),
          ],
        ),
        if (lineas.length > 4)
          pw.Text('… y ${lineas.length - 4} línea(s) más', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
      ]);
    }

    return pw.Container(
      width: 150 * mm,
      height: 100 * mm,
      padding: const pw.EdgeInsets.all(1.5 * mm),
      child: pw.Container(
        decoration: pw.BoxDecoration(border: pw.Border.all(width: 1.7)),
        child: pw.Column(children: [
          pw.Container(
            height: 26 * mm,
            padding: const pw.EdgeInsets.fromLTRB(2.5 * mm, 1.5 * mm, 2.5 * mm, 1 * mm),
            decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 1.4))),
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Expanded(
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text(lpn, style: pw.TextStyle(fontSize: tamLpn, fontWeight: pw.FontWeight.bold)),
                  pw.Text(fRec.isEmpty ? 'REIMPRESA: ${DateFormat('dd-MM-yyyy HH:mm').format(DateTime.now())}' : 'FECHA RECP: $fRec',
                      style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                ]),
              ),
              pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: lpn, width: 22 * mm, height: 22 * mm),
            ]),
          ),
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 2.5 * mm),
              child: lineas.isEmpty
                  ? pw.Center(child: pw.Text('SIN STOCK EN EL WMS', style: pw.TextStyle(fontSize: 28, fontWeight: pw.FontWeight.bold)))
                  : cuerpo,
            ),
          ),
        ]),
      ),
    );
  }

  for (final e in etiquetas) {
    if (a4) {
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(10 * mm),
        build: (_) => pw.Center(child: pw.FittedBox(child: etiqueta(e))),
      ));
    } else {
      doc.addPage(pw.Page(pageFormat: formato15x10, margin: pw.EdgeInsets.zero, build: (_) => etiqueta(e)));
    }
  }
  return doc.save();
}
