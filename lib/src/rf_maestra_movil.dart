// Maestra de productos en el celular.
// Al escribir o escanear el SKU:
//   · si ya está en la maestra, muestra su nombre y sus empaques (unidad, display, caja, caja master) y deja agregar
//     o corregir empaques sin volver a escribir todo;
//   · si no está, busca el SKU en las OC de NetSuite abiertas para recepción y trae nombre, proveedor y caja;
//   · arriba lista los SKU de las OC abiertas que faltan en la maestra o no tienen código de barras.
// Solo lee, crea y actualiza filas de maestra_sku: nunca borra.
part of '../main.dart';

class _EmpaqueMaestra {
  String tipo; // UNIDAD, DISPLAY, CAJA, CAJA_MASTER (o lo que ya tenga la fila)
  String ean;
  int multiplo;
  double peso, alto, ancho, largo;
  final String? eanOriginal; // fila que ya existe en la maestra (para actualizarla); null = nueva
  final String? tipoOriginal;
  _EmpaqueMaestra({
    required this.tipo,
    required this.ean,
    required this.multiplo,
    this.peso = 0,
    this.alto = 0,
    this.ancho = 0,
    this.largo = 0,
    this.eanOriginal,
    this.tipoOriginal,
  });
  bool get esNuevo => eanOriginal == null;
}

const _tiposEmpaque = <String, String>{
  'UNIDAD': 'UNIDAD / SACHET',
  'DISPLAY': 'DISPLAY',
  'CAJA': 'CAJA',
  'CAJA_MASTER': 'CAJA MASTER',
};

String _nombreTipoEmpaque(String t) {
  final u = t.toUpperCase();
  if (u == 'UN') return 'UNIDAD';
  return _tiposEmpaque[u] ?? u;
}

class _MaestraMovil extends StatefulWidget {
  final void Function(String texto, {Color color}) notificar;
  final String Function(Object e) mensajeError;
  const _MaestraMovil({required this.notificar, required this.mensajeError});
  @override
  State<_MaestraMovil> createState() => _MaestraMovilState();
}

class _MaestraMovilState extends State<_MaestraMovil> {
  final _txtSku = TextEditingController();
  final _txtDesc = TextEditingController();
  final _txtMarca = TextEditingController();

  bool _buscando = false;
  bool _guardando = false;
  String? _skuCargado; // SKU que se está viendo
  bool _existe = false; // ya estaba en la maestra
  String? _origen; // de dónde vinieron los datos de un SKU nuevo
  List<_EmpaqueMaestra> _empaques = [];

  // SKU de OC abiertas que faltan en la maestra o no tienen código de barras
  bool _cargandoPendientes = true;
  List<Map<String, String>> _pendientes = [];

  @override
  void initState() {
    super.initState();
    _cargarPendientes();
  }

  @override
  void dispose() {
    _txtSku.dispose();
    _txtDesc.dispose();
    _txtMarca.dispose();
    super.dispose();
  }

  String _txt(dynamic v) => (v ?? '').toString().trim();
  int _ent(dynamic v) => int.tryParse(_txt(v).split('.').first) ?? 0;
  double _dec(dynamic v) => double.tryParse(_txt(v)) ?? 0;

  bool _sinCodigoReal(String sku, String ean) => ean.isEmpty || ean.toUpperCase() == sku.toUpperCase();
  bool _descPobre(String d) {
    final u = d.toUpperCase();
    return u.isEmpty || u == 'DESC' || u == 'SKU BODEGA';
  }

  Future<void> _cargarPendientes() async {
    setState(() => _cargandoPendientes = true);
    try {
      final det = await supabase
          .from('asn_detalle')
          .select('sku, descripcion_proveedor, asn_cabecera!inner(numero_oc, proveedor, estado, bodega)')
          .inFilter('asn_cabecera.estado', ['PENDIENTE', 'EN_RECEPCION'])
          .eq('asn_cabecera.bodega', bodegaActiva)
          .limit(800);
      final porSku = <String, Map<String, String>>{};
      for (final r in det) {
        final sku = _txt(r['sku']).toUpperCase();
        if (sku.isEmpty) continue;
        final cab = r['asn_cabecera'] is Map ? r['asn_cabecera'] as Map : const {};
        porSku.putIfAbsent(sku, () => {
              'sku': sku,
              'desc': _txt(r['descripcion_proveedor']),
              'oc': _txt(cab['numero_oc']),
            });
      }
      if (porSku.isEmpty) {
        if (mounted) setState(() { _pendientes = []; _cargandoPendientes = false; });
        return;
      }
      final filas = await supabase
          .from('maestra_sku')
          .select('sku, codigo_barras, descripcion')
          .inFilter('sku', porSku.keys.toList());
      final enMaestra = <String, List<Map>>{};
      for (final f in filas) {
        enMaestra.putIfAbsent(_txt(f['sku']).toUpperCase(), () => []).add(f);
      }
      final lista = <Map<String, String>>[];
      for (final e in porSku.entries) {
        final rows = enMaestra[e.key];
        if (rows == null) {
          lista.add({...e.value, 'motivo': 'NO ESTÁ'});
        } else if (rows.every((f) => _sinCodigoReal(e.key, _txt(f['codigo_barras'])))) {
          lista.add({...e.value, 'motivo': 'SIN CÓDIGO'});
        } else if (rows.every((f) => _descPobre(_txt(f['descripcion'])))) {
          lista.add({...e.value, 'motivo': 'SIN NOMBRE'});
        }
      }
      lista.sort((a, b) => a['sku']!.compareTo(b['sku']!));
      if (mounted) setState(() { _pendientes = lista; _cargandoPendientes = false; });
    } catch (_) {
      // Si no se pudo leer (permisos o sin conexión) la pantalla sigue funcionando sin la lista.
      if (mounted) setState(() { _pendientes = []; _cargandoPendientes = false; });
    }
  }

  Future<void> _buscar([String? codigo]) async {
    var sku = (codigo ?? _txtSku.text).trim().toUpperCase();
    if (sku.isEmpty) return;
    _txtSku.text = sku;
    FocusScope.of(context).unfocus();
    setState(() { _buscando = true; });
    try {
      // Si escanearon un código de barras, se busca el SKU que lo tiene
      var filas = await supabase.from('maestra_sku').select().eq('sku', sku);
      if (filas.isEmpty) {
        final porEan = await supabase.from('maestra_sku').select('sku').eq('codigo_barras', sku).limit(1);
        if (porEan.isNotEmpty) {
          sku = _txt(porEan.first['sku']).toUpperCase();
          _txtSku.text = sku;
          filas = await supabase.from('maestra_sku').select().eq('sku', sku);
        }
      }
      if (filas.isNotEmpty) {
        final orden = {'UNIDAD': 0, 'UN': 0, 'DISPLAY': 1, 'CAJA': 2, 'CAJA_MASTER': 3};
        final emp = filas.map((f) => _EmpaqueMaestra(
              tipo: _txt(f['unidad_medida']).toUpperCase().isEmpty ? 'UNIDAD' : _txt(f['unidad_medida']).toUpperCase(),
              ean: _txt(f['codigo_barras']),
              multiplo: _ent(f['multiplo']) < 1 ? 1 : _ent(f['multiplo']),
              peso: _dec(f['peso_kg']),
              alto: _dec(f['alto_cm']),
              ancho: _dec(f['ancho_cm']),
              largo: _dec(f['largo_cm']),
              eanOriginal: _txt(f['codigo_barras']),
              tipoOriginal: _txt(f['unidad_medida']),
            )).toList()
          ..sort((a, b) => (orden[a.tipo] ?? 9).compareTo(orden[b.tipo] ?? 9) != 0
              ? (orden[a.tipo] ?? 9).compareTo(orden[b.tipo] ?? 9)
              : a.multiplo.compareTo(b.multiplo));
        String desc = '';
        String marca = '';
        for (final f in filas) {
          if (desc.isEmpty && !_descPobre(_txt(f['descripcion']))) desc = _txt(f['descripcion']);
          if (marca.isEmpty && _txt(f['marca']).isNotEmpty && _txt(f['marca']).toUpperCase() != 'ESTANDAR') marca = _txt(f['marca']);
        }
        if (desc.isEmpty) desc = _txt(filas.first['descripcion']);
        if (marca.isEmpty) marca = _txt(filas.first['marca']);
        // Si el nombre de la maestra está vacío, se propone el de la OC
        String? origen;
        final marcaPobre = marca.isEmpty || marca.toUpperCase() == 'ESTANDAR';
        if (_descPobre(desc) || marcaPobre) {
          final oc = await _datosDeOc(sku);
          final avisos = <String>[];
          if (oc != null && _descPobre(desc) && _txt(oc['desc']).isNotEmpty) {
            desc = _txt(oc['desc']);
            avisos.add('nombre');
          }
          if (oc != null && marcaPobre && _txt(oc['proveedor']).isNotEmpty) {
            marca = _txt(oc['proveedor']);
            avisos.add('proveedor');
          }
          if (avisos.isNotEmpty) {
            origen = '${avisos.join(' y ')[0].toUpperCase()}${avisos.join(' y ').substring(1)} tomado de la OC ${oc!['oc']} (NetSuite): revíselo y guarde.';
          }
        }
        setState(() {
          _skuCargado = sku;
          _existe = true;
          _origen = origen;
          _empaques = emp;
          _txtDesc.text = desc.toUpperCase();
          _txtMarca.text = marca.toUpperCase();
        });
      } else {
        final oc = await _datosDeOc(sku);
        final mult = oc == null ? 0 : _ent(oc['mult']);
        setState(() {
          _skuCargado = sku;
          _existe = false;
          _origen = oc == null
              ? 'SKU nuevo: no está en la maestra ni en las OC abiertas. Complete los datos.'
              : 'SKU nuevo: datos de la OC ${oc['oc']} (NetSuite). Revise y agregue el código de barras.';
          _txtDesc.text = _txt(oc?['desc']).toUpperCase();
          _txtMarca.text = _txt(oc?['proveedor']).toUpperCase();
          _empaques = [
            _EmpaqueMaestra(tipo: 'UNIDAD', ean: '', multiplo: 1),
            if (mult > 1) _EmpaqueMaestra(tipo: 'CAJA', ean: '', multiplo: mult),
          ];
        });
      }
    } catch (e) {
      widget.notificar('No se pudo buscar el SKU: ${widget.mensajeError(e)}', color: const Color(0xFFDC2626));
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  /// Datos del SKU en las OC de NetSuite cargadas para recepción (la más reciente).
  Future<Map<String, dynamic>?> _datosDeOc(String sku) async {
    try {
      final r = await supabase
          .from('asn_detalle')
          .select('descripcion_proveedor, multiplo_empaque, asn_cabecera!inner(numero_oc, proveedor)')
          .eq('sku', sku)
          .order('id', ascending: false)
          .limit(1);
      if (r.isEmpty) return null;
      final cab = r.first['asn_cabecera'] is Map ? r.first['asn_cabecera'] as Map : const {};
      return {
        'desc': r.first['descripcion_proveedor'],
        'mult': r.first['multiplo_empaque'],
        'oc': cab['numero_oc'],
        'proveedor': cab['proveedor'],
      };
    } catch (_) {
      return null;
    }
  }

  void _limpiar() {
    setState(() {
      _skuCargado = null;
      _existe = false;
      _origen = null;
      _empaques = [];
      _txtSku.clear();
      _txtDesc.clear();
      _txtMarca.clear();
    });
  }

  Future<String?> _escanear(String titulo) async {
    final cod = await showDialog<String>(context: context, builder: (_) => _DialogoEscanerVivo(titulo: titulo));
    if (cod == null || cod.trim().isEmpty) return null;
    return cod.trim().toUpperCase();
  }

  /// Agregar o corregir un empaque (tipo, código de barras, unidades, medidas).
  Future<void> _editarEmpaque({_EmpaqueMaestra? emp}) async {
    final nuevo = emp == null;
    String tipo = emp?.tipo ?? (_empaques.any((e) => e.tipo == 'UNIDAD' || e.tipo == 'UN') ? 'CAJA' : 'UNIDAD');
    if (tipo == 'UN') tipo = 'UNIDAD';
    final txtEan = TextEditingController(
        text: (emp == null || (_skuCargado != null && _sinCodigoReal(_skuCargado!, emp.ean))) ? '' : emp.ean);
    final txtMult = TextEditingController(text: '${emp?.multiplo ?? (tipo == 'UNIDAD' ? 1 : '')}');
    final txtPeso = TextEditingController(text: (emp?.peso ?? 0) > 0 ? '${emp!.peso}' : '');
    final txtAlto = TextEditingController(text: (emp?.alto ?? 0) > 0 ? '${emp!.alto}' : '');
    final txtAncho = TextEditingController(text: (emp?.ancho ?? 0) > 0 ? '${emp!.ancho}' : '');
    final txtLargo = TextEditingController(text: (emp?.largo ?? 0) > 0 ? '${emp!.largo}' : '');
    bool verMedidas = (emp?.peso ?? 0) > 0 || (emp?.alto ?? 0) > 0;
    String? error;
    final tiposVisibles = {..._tiposEmpaque.keys, if (!_tiposEmpaque.containsKey(tipo)) tipo};

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final esUnidad = tipo == 'UNIDAD';
        return AlertDialog(
          title: Text(nuevo ? 'Agregar empaque' : 'Corregir empaque', style: const TextStyle(fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('¿Qué es?', style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: tiposVisibles.map((t) => ChoiceChip(
                  label: Text(_nombreTipoEmpaque(t)),
                  selected: tipo == t,
                  onSelected: (emp != null && !emp.esNuevo) ? null : (_) => setD(() {
                    tipo = t;
                    if (t == 'UNIDAD') txtMult.text = '1';
                  }),
                )).toList()),
            if (emp != null && !emp.esNuevo)
              const Padding(padding: EdgeInsets.only(top: 4), child: Text('El tipo de un empaque guardado no se cambia: agregue otro.',
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)))),
            const SizedBox(height: 10),
            TextField(
              controller: txtEan,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [UpperCaseTextFormatter()],
              decoration: InputDecoration(
                labelText: 'Código de barras',
                prefixIcon: const Icon(Icons.barcode_reader),
                suffixIcon: IconButton(icon: const Icon(Icons.qr_code_scanner), onPressed: () async {
                  final c = await _escanear('Escanear código de barras');
                  if (c != null) setD(() => txtEan.text = c);
                }),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: txtMult,
              enabled: !esUnidad,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: esUnidad ? 'Unidades: 1' : 'Unidades que trae ${tipo == 'DISPLAY' ? 'el display' : 'la caja'}',
                helperText: esUnidad ? null : 'Ej: una caja de 48 sachets = 48',
              ),
            ),
            const SizedBox(height: 6),
            TextButton.icon(
              onPressed: () => setD(() => verMedidas = !verMedidas),
              icon: Icon(verMedidas ? Icons.expand_less : Icons.expand_more),
              label: const Text('Peso y medidas (opcional)'),
            ),
            if (verMedidas) ...[
              TextField(controller: txtPeso, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Peso bruto (KG)')),
              Row(children: [
                Expanded(child: TextField(controller: txtAlto, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Alto (CM)'))),
                const SizedBox(width: 6),
                Expanded(child: TextField(controller: txtAncho, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Ancho (CM)'))),
                const SizedBox(width: 6),
                Expanded(child: TextField(controller: txtLargo, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Largo (CM)'))),
              ]),
            ],
            if (error != null)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!,
                  style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.bold, fontSize: 12.5))),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCELAR')),
            ElevatedButton(
              onPressed: () {
                final ean = txtEan.text.trim().toUpperCase();
                final mult = esUnidad ? 1 : (int.tryParse(txtMult.text.trim()) ?? 0);
                if (ean.isEmpty) { setD(() => error = 'Escanee o escriba el código de barras.'); return; }
                if (mult < 1) { setD(() => error = 'Indique cuántas unidades trae.'); return; }
                if (!esUnidad && mult == 1) { setD(() => error = 'Un display o una caja trae más de 1 unidad.'); return; }
                final repetido = _empaques.any((e) => !identical(e, emp) && e.ean.toUpperCase() == ean);
                if (repetido) { setD(() => error = 'Ese código ya está en otro empaque de este SKU.'); return; }
                Navigator.pop(ctx, true);
              },
              child: Text(nuevo ? 'AGREGAR' : 'LISTO'),
            ),
          ],
        );
      }),
    );
    if (ok != true) return;
    final e = emp ?? _EmpaqueMaestra(tipo: tipo, ean: '', multiplo: 1);
    setState(() {
      e.tipo = tipo;
      e.ean = txtEan.text.trim().toUpperCase();
      e.multiplo = tipo == 'UNIDAD' ? 1 : (int.tryParse(txtMult.text.trim()) ?? 1);
      e.peso = double.tryParse(txtPeso.text.replaceAll(',', '.').trim()) ?? 0;
      e.alto = double.tryParse(txtAlto.text.replaceAll(',', '.').trim()) ?? 0;
      e.ancho = double.tryParse(txtAncho.text.replaceAll(',', '.').trim()) ?? 0;
      e.largo = double.tryParse(txtLargo.text.replaceAll(',', '.').trim()) ?? 0;
      if (nuevo) _empaques.add(e);
    });
  }

  Future<void> _guardar() async {
    final sku = _skuCargado;
    if (sku == null) return;
    final desc = _txtDesc.text.trim().toUpperCase();
    final marca = _txtMarca.text.trim().toUpperCase();
    if (desc.isEmpty) { widget.notificar('Escriba el nombre del producto.', color: const Color(0xFFDC2626)); return; }
    final sinCodigo = _empaques.where((e) => e.ean.trim().isEmpty).toList();
    if (sinCodigo.isNotEmpty) {
      widget.notificar('Falta el código de barras de ${_nombreTipoEmpaque(sinCodigo.first.tipo)}: agréguelo con el lápiz o quítelo con la X.',
          color: const Color(0xFFDC2626));
      return;
    }
    final validos = _empaques.where((e) => e.ean.trim().isNotEmpty).toList();
    if (validos.isEmpty) { widget.notificar('Agregue al menos un código de barras.', color: const Color(0xFFDC2626)); return; }
    setState(() => _guardando = true);
    try {
      // Un código de barras no puede ser de otro SKU
      final eans = validos.map((e) => e.ean).toSet().toList();
      final otros = await supabase.from('maestra_sku').select('sku, codigo_barras').inFilter('codigo_barras', eans).neq('sku', sku);
      final choque = otros.toList();
      if (choque.isNotEmpty) {
        widget.notificar('El código ${choque.first['codigo_barras']} ya es del SKU ${choque.first['sku']}. Revíselo.',
            color: const Color(0xFFDC2626));
        return;
      }
      int creados = 0, corregidos = 0;
      for (final e in validos) {
        final datos = {
          'codigo_barras': e.ean,
          'multiplo': e.multiplo,
          'unidad_medida': e.tipo,
          'descripcion': desc,
          'marca': marca,
          'peso_kg': e.peso,
          'alto_cm': e.alto,
          'ancho_cm': e.ancho,
          'largo_cm': e.largo,
        };
        if (e.esNuevo) {
          await supabase.from('maestra_sku').upsert({'sku': sku, ...datos});
          creados++;
        } else {
          // Se actualiza la fila tal como está en pantalla (código, unidades y medidas)
          var q = supabase.from('maestra_sku').update(datos).eq('sku', sku).eq('codigo_barras', e.eanOriginal!);
          q = (e.tipoOriginal == null || e.tipoOriginal!.isEmpty)
              ? q.isFilter('unidad_medida', null)
              : q.eq('unidad_medida', e.tipoOriginal!);
          await q;
          corregidos++;
        }
      }
      // El nombre y la marca quedan iguales en todas las filas del SKU
      await supabase.from('maestra_sku').update({'descripcion': desc, 'marca': marca}).eq('sku', sku);
      widget.notificar('SKU $sku guardado: $creados empaque(s) nuevo(s), $corregidos actualizado(s).',
          color: const Color(0xFF047857));
      await _buscar(sku);
      _cargarPendientes();
    } catch (ex) {
      widget.notificar('Error guardando en la maestra: ${widget.mensajeError(ex)}', color: const Color(0xFFDC2626));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Widget _filaEmpaque(_EmpaqueMaestra e) {
    final sinCodigo = _skuCargado != null && _sinCodigoReal(_skuCargado!, e.ean);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: sinCodigo ? const Color(0xFFFDBA74) : const Color(0xFFCBD5E1)),
        color: sinCodigo ? const Color(0xFFFFF7ED) : null,
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: const Color(0xFFE0F2FE), borderRadius: BorderRadius.circular(20)),
          child: Text(_nombreTipoEmpaque(e.tipo), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF075985))),
        ),
        const SizedBox(width: 8),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.ean.isEmpty ? 'Falta el código de barras' : (sinCodigo ? 'Sin código de barras (usa el SKU)' : e.ean),
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13,
                  color: (e.ean.isEmpty || sinCodigo) ? const Color(0xFFC2410C) : null)),
          Text(e.multiplo > 1 ? 'Trae ${e.multiplo} unidades' : '1 unidad',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
        ])),
        IconButton(tooltip: 'Corregir', icon: const Icon(Icons.edit_outlined), onPressed: () => _editarEmpaque(emp: e)),
        if (e.esNuevo)
          IconButton(tooltip: 'Quitar', icon: const Icon(Icons.close, color: Colors.red),
              onPressed: () => setState(() => _empaques.remove(e))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 86),
      children: [
        _TarjetaMovil(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('MAESTRA DE PRODUCTOS', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 4),
            const Text('Escriba o escanee el SKU: si ya existe verá su nombre y sus empaques.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: TextField(
                controller: _txtSku,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [UpperCaseTextFormatter()],
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _buscar(),
                decoration: InputDecoration(
                  labelText: 'SKU o código de barras',
                  suffixIcon: IconButton(icon: const Icon(Icons.qr_code_scanner), onPressed: () async {
                    final c = await _escanear('Escanear SKU o código de barras');
                    if (c != null) _buscar(c);
                  }),
                ),
              )),
              const SizedBox(width: 8),
              SizedBox(height: 48, child: ElevatedButton(
                onPressed: _buscando ? null : () => _buscar(),
                child: _buscando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('BUSCAR'),
              )),
            ]),
          ]),
        ),
        // Pendientes de revisión de la maestra (script 118): códigos por escanear y pesos por revisar
        if (_skuCargado == null) ...[
          const SizedBox(height: 10),
          _RevisionMaestra(notificar: widget.notificar, mensajeError: widget.mensajeError, abrirSku: _buscar),
        ],
        if (_skuCargado == null) ...[
          const SizedBox(height: 10),
          _TarjetaMovil(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(child: Text('SKU DE OC ABIERTAS POR COMPLETAR', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.refresh), onPressed: _cargarPendientes),
              ]),
              if (_cargandoPendientes)
                const LinearProgressIndicator()
              else if (_pendientes.isEmpty)
                const Text('Todos los SKU de las OC abiertas ya están en la maestra con su código de barras.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF047857)))
              else ...[
                Text('${_pendientes.length} SKU. Toque uno para completarlo.', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                const SizedBox(height: 6),
                ..._pendientes.map((p) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(p['sku']!, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${p['desc']!.isEmpty ? 'Sin nombre' : p['desc']}  ·  OC ${p['oc']}', maxLines: 2),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                            color: p['motivo'] == 'NO ESTÁ' ? const Color(0xFFFEE2E2) : const Color(0xFFFFEDD5),
                            borderRadius: BorderRadius.circular(20)),
                        child: Text(p['motivo']!, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold,
                            color: p['motivo'] == 'NO ESTÁ' ? const Color(0xFFB91C1C) : const Color(0xFFC2410C))),
                      ),
                      onTap: () => _buscar(p['sku']),
                    )),
              ],
            ]),
          ),
        ],
        if (_skuCargado != null) ...[
          const SizedBox(height: 10),
          _TarjetaMovil(
            borderColor: _existe ? const Color(0xFF6EE7B7) : const Color(0xFFFDBA74),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(_existe ? Icons.check_circle : Icons.new_releases_outlined,
                    color: _existe ? const Color(0xFF047857) : const Color(0xFFC2410C)),
                const SizedBox(width: 6),
                Expanded(child: Text(_existe ? '$_skuCargado YA ESTÁ EN LA MAESTRA' : '$_skuCargado ES NUEVO',
                    style: TextStyle(fontWeight: FontWeight.w900,
                        color: _existe ? const Color(0xFF047857) : const Color(0xFFC2410C)))),
                IconButton(tooltip: 'Otro SKU', icon: const Icon(Icons.close), onPressed: _limpiar),
              ]),
              if (_origen != null)
                Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_origen!,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF9A3412)))),
              TextField(controller: _txtDesc, textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()], maxLines: null,
                  decoration: const InputDecoration(labelText: 'Nombre del producto')),
              const SizedBox(height: 6),
              TextField(controller: _txtMarca, textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()], decoration: const InputDecoration(labelText: 'Marca / proveedor')),
              const SizedBox(height: 12),
              const Text('EMPAQUES Y CÓDIGOS DE BARRAS', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
              const SizedBox(height: 6),
              ..._empaques.map(_filaEmpaque),
              OutlinedButton.icon(
                onPressed: () => _editarEmpaque(),
                icon: const Icon(Icons.add),
                label: const Text('AGREGAR DISPLAY, CAJA O CAJA MASTER'),
              ),
              const SizedBox(height: 12),
              SizedBox(width: double.infinity, height: 46, child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
                onPressed: _guardando ? null : _guardar,
                icon: _guardando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save_outlined),
                label: Text(_existe ? 'GUARDAR CAMBIOS' : 'CREAR EN LA MAESTRA'),
              )),
            ]),
          ),
        ],
      ],
    );
  }
}
