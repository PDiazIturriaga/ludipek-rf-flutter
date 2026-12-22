// Pendientes de revisión de la maestra, dentro de la pantalla Maestra del celular.
// La lista la calcula el servidor en vivo (wms_maestra_revision_pendientes, script 118):
//   · códigos imposibles y códigos dudosos de la revisión → escanear el empaque;
//   · unidades, displays y packs con código interno → escanear su EAN (o marcar que no trae);
//   · unidades sin peso y empaques cuyo peso no cuadra → pesar.
// Cada cambio lo guarda wms_maestra_revision_resolver, que valida el código y deja registro
// (quién, cuándo, antes y después). No borra nada y no toca el resto de la pantalla Maestra.
part of '../main.dart';

class _RevisionMaestra extends StatefulWidget {
  final void Function(String texto, {Color color}) notificar;
  final String Function(Object e) mensajeError;
  final Future<void> Function(String sku) abrirSku;
  const _RevisionMaestra({required this.notificar, required this.mensajeError, required this.abrirSku});
  @override
  State<_RevisionMaestra> createState() => _RevisionMaestraState();
}

class _RevisionMaestraState extends State<_RevisionMaestra> {
  static const _grupos = <String, String>{
    'TODOS': 'Todos',
    'ALTA': 'Faltan en maestra',
    'CODIGO': 'Códigos a revisar',
    'EAN': 'Escanear EAN',
    'PESO': 'Pesar',
  };

  bool _cargando = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  String _grupo = 'TODOS';
  bool _soloConStock = false;
  int _mostrar = 40;
  final _txtFiltro = TextEditingController();

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _txtFiltro.dispose();
    super.dispose();
  }

  String _t(dynamic v) => (v ?? '').toString().trim();
  double _n(dynamic v) => double.tryParse(_t(v)) ?? 0;
  String _usuario() => (usuarioActivo?['usuario'] ?? 'APP_RF').toString();

  String _grupoDe(String tipo) {
    if (tipo == 'FALTA_EN_MAESTRA') return 'ALTA';
    if (tipo == 'CODIGO_IMPOSIBLE' || tipo == 'CODIGO_DUDOSO') return 'CODIGO';
    if (tipo == 'SIN_EAN') return 'EAN';
    return 'PESO';
  }

  String _etiquetaTipo(String tipo) {
    switch (tipo) {
      case 'FALTA_EN_MAESTRA':
        return 'FALTA EN MAESTRA';
      case 'CODIGO_IMPOSIBLE':
        return 'CÓDIGO IMPOSIBLE';
      case 'CODIGO_DUDOSO':
        return 'CONFIRMAR CÓDIGO';
      case 'SIN_EAN':
        return 'SIN EAN';
      case 'SIN_PESO':
        return 'SIN PESO';
      case 'PESO_NO_CUADRA':
        return 'PESO NO CUADRA';
    }
    return tipo;
  }

  Color _colorTipo(String tipo) {
    switch (_grupoDe(tipo)) {
      case 'ALTA':
        return const Color(0xFF7C3AED);
      case 'CODIGO':
        return const Color(0xFFB91C1C);
      case 'EAN':
        return const Color(0xFFC2410C);
    }
    return const Color(0xFF1D4ED8);
  }

  String _empaque(Map<String, dynamic> it) {
    if (_t(it['tipo']) == 'FALTA_EN_MAESTRA') return _t(it['marca']).isEmpty ? 'ARTÍCULO NUEVO' : _t(it['marca']).toUpperCase();
    final um = _t(it['unidad_medida']).toUpperCase();
    final mult = _n(it['multiplo']).round();
    final nombre = um == 'CAJA_MASTER' ? 'CAJA MASTER' : (um == 'UN' ? 'UNIDAD' : um);
    return mult > 1 ? '$nombre de $mult u.' : nombre;
  }

  String _miles(num v) {
    final s = v.round().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
      b.write(s[i]);
    }
    return b.toString();
  }

  /// Dígito verificador GS1 (EAN-8, UPC-12, EAN-13, GTIN-14), igual que wms_gtin_valido en el servidor.
  bool _gtinValido(String c) {
    if (!RegExp(r'^[0-9]+$').hasMatch(c) || ![8, 12, 13, 14].contains(c.length)) return false;
    var suma = 0;
    final cuerpo = c.substring(0, c.length - 1);
    for (var i = 0; i < cuerpo.length; i++) {
      final d = int.parse(cuerpo[cuerpo.length - 1 - i]);
      suma += i % 2 == 0 ? d * 3 : d;
    }
    return (10 - suma % 10) % 10 == int.parse(c[c.length - 1]);
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final dynamic res = await supabase.rpc('wms_maestra_revision_pendientes', params: {'p_bodega': bodegaActiva});
      final lista = <Map<String, dynamic>>[];
      if (res is List) {
        for (final r in res) {
          if (r is Map) lista.add(Map<String, dynamic>.from(r));
        }
      }
      if (mounted) {
        setState(() {
          _items = lista;
          _cargando = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _items = [];
          _cargando = false;
          _error = widget.mensajeError(e);
        });
      }
    }
  }

  List<Map<String, dynamic>> get _filtrados {
    final f = _txtFiltro.text.trim().toUpperCase();
    return _items.where((it) {
      if (_grupo != 'TODOS' && _grupoDe(_t(it['tipo'])) != _grupo) return false;
      if (_soloConStock && _n(it['stock']) <= 0) return false;
      if (f.isEmpty) return true;
      return _t(it['sku']).toUpperCase().contains(f) ||
          _t(it['descripcion']).toUpperCase().contains(f) ||
          _t(it['marca']).toUpperCase().contains(f) ||
          _t(it['codigo']).toUpperCase() == f ||
          _t(it['unidad_codigo']).toUpperCase() == f;
    }).toList();
  }

  Future<String?> _escanear(String titulo) async {
    final cod = await showDialog<String>(context: context, builder: (_) => _DialogoEscanerVivo(titulo: titulo));
    if (cod == null || cod.trim().isEmpty) return null;
    return leerCodigoProducto(cod)['codigo']!.trim().toUpperCase();   // QR GS1 → solo el código del producto
  }

  Future<bool> _llamar(Map<String, dynamic> fila, String accion, {String? codigo, double? pesoGr}) async {
    try {
      final dynamic res = await supabase.rpc('wms_maestra_revision_resolver', params: {
        'p_sku': _t(fila['sku']),
        'p_unidad_medida': _t(fila['unidad_medida']),
        'p_multiplo': _n(fila['multiplo']).round(),
        'p_codigo_actual': _t(fila['codigo']),
        'p_accion': accion,
        'p_codigo': codigo,
        'p_peso_gr': pesoGr,
        'p_usuario': _usuario(),
      });
      final msg = res is Map ? _t(res['mensaje']) : 'Guardado.';
      widget.notificar(msg.isEmpty ? 'Guardado.' : msg, color: const Color(0xFF047857));
      return true;
    } catch (e) {
      widget.notificar(widget.mensajeError(e), color: const Color(0xFFDC2626));
      return false;
    }
  }

  Widget _cabeceraDialogo(Map<String, dynamic> it) {
    final tipo = _t(it['tipo']);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_t(it['descripcion']), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Text('Empaque: ${_empaque(it)}  ·  Stock WMS: ${_miles(_n(it['stock']))} u.',
          style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
      Text('Código actual: ${_t(it['codigo'])}', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
      const SizedBox(height: 8),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _colorTipo(tipo).withAlpha(20),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _colorTipo(tipo).withAlpha(90)),
        ),
        child: Text(_t(it['motivo']), style: TextStyle(fontSize: 12.5, color: _colorTipo(tipo), fontWeight: FontWeight.w600)),
      ),
    ]);
  }

  /// Escanear o confirmar el código de un empaque.
  Future<void> _resolverCodigo(Map<String, dynamic> it) async {
    final txt = TextEditingController();
    String? error;
    bool guardando = false;
    final tipo = _t(it['tipo']);
    final listo = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Future<void> guardar(String accion) async {
          final cod = leerCodigoProducto(txt.text)['codigo']!.trim().toUpperCase();
          if (accion == 'CODIGO') {
            if (cod.isEmpty) {
              setD(() => error = 'Escanee o escriba el código del empaque.');
              return;
            }
            if (RegExp(r'^[0-9]+$').hasMatch(cod) && !_gtinValido(cod)) {
              setD(() => error = 'El código $cod no es válido: vuelva a escanear.');
              return;
            }
            if (cod == _t(it['unidad_codigo']).toUpperCase() && _n(it['multiplo']) > 1) {
              setD(() => error = 'Ese es el código de la unidad. Escanee el ${_empaque(it).toLowerCase()}.');
              return;
            }
          }
          setD(() {
            guardando = true;
            error = null;
          });
          final ok = await _llamar(it, accion, codigo: accion == 'CODIGO' ? cod : null);
          if (!ctx.mounted) return;
          if (ok) {
            Navigator.pop(ctx, true);
          } else {
            setD(() => guardando = false);
          }
        }

        return AlertDialog(
          title: Text('${_t(it['sku'])} · ${_etiquetaTipo(tipo)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _cabeceraDialogo(it),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                onPressed: guardando
                    ? null
                    : () async {
                        final c = await _escanear('Escanear ${_empaque(it).toLowerCase()}');
                        if (c != null) setD(() => txt.text = c);
                      },
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('ESCANEAR CÓDIGO'),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: txt,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [UpperCaseTextFormatter()],
              decoration: const InputDecoration(labelText: 'Código leído', prefixIcon: Icon(Icons.barcode_reader)),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.bold, fontSize: 12.5)),
              ),
          ])),
          actions: [
            TextButton(onPressed: guardando ? null : () => guardar('SIN_CODIGO'), child: const Text('NO TRAE CÓDIGO')),
            TextButton(onPressed: guardando ? null : () => Navigator.pop(ctx, false), child: const Text('CANCELAR')),
            ElevatedButton(
              onPressed: guardando ? null : () => guardar('CODIGO'),
              child: guardando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('GUARDAR'),
            ),
          ],
        );
      }),
    );
    txt.dispose();
    if (listo == true) await _cargar();
  }

  /// Pesar la unidad o el empaque. En "peso no cuadra" se pueden corregir los dos.
  Future<void> _resolverPeso(Map<String, dynamic> it) async {
    final tipo = _t(it['tipo']);
    final esEmpaque = tipo == 'PESO_NO_CUADRA';
    final pesoFila = _n(it['peso_fila']);
    final pesoUnidad = _n(it['peso_unidad']);
    String ini(double v) => v > 0 ? (v == v.roundToDouble() ? v.round().toString() : v.toString()) : '';
    final txtUnidad = TextEditingController(text: esEmpaque ? ini(pesoUnidad) : '');
    final txtEmpaque = TextEditingController(text: esEmpaque ? ini(pesoFila) : '');
    String? error;
    bool guardando = false;
    final filaUnidad = <String, dynamic>{
      'sku': it['sku'],
      'unidad_medida': it['unidad_um'],
      'multiplo': 1,
      'codigo': it['unidad_codigo'],
    };
    final listo = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        double? leer(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '.').trim());

        Future<void> guardar() async {
          final u = leer(txtUnidad);
          final e = esEmpaque ? leer(txtEmpaque) : null;
          if (u == null || u <= 0) {
            setD(() => error = 'Escriba el peso de la unidad en gramos.');
            return;
          }
          if (esEmpaque && (e == null || e <= 0)) {
            setD(() => error = 'Escriba el peso del empaque en gramos.');
            return;
          }
          if (esEmpaque && e! < u) {
            setD(() => error = 'El empaque no puede pesar menos que una unidad.');
            return;
          }
          setD(() {
            guardando = true;
            error = null;
          });
          var ok = true;
          if (!esEmpaque) {
            ok = await _llamar(it, 'PESO', pesoGr: u);
          } else {
            if (u != pesoUnidad) ok = await _llamar(filaUnidad, 'PESO', pesoGr: u);
            if (ok && e != pesoFila) ok = await _llamar(it, 'PESO', pesoGr: e);
            if (ok && u == pesoUnidad && e == pesoFila) ok = await _llamar(it, 'PESO_OK');
          }
          if (!ctx.mounted) return;
          if (ok) {
            Navigator.pop(ctx, true);
          } else {
            setD(() => guardando = false);
          }
        }

        return AlertDialog(
          title: Text('${_t(it['sku'])} · ${_etiquetaTipo(tipo)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _cabeceraDialogo(it),
            const SizedBox(height: 12),
            TextField(
              controller: txtUnidad,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Peso de 1 unidad con su empaque (gramos)',
                helperText: 'Ej: un Churu de 4 tubos = 74',
                suffixText: 'g',
              ),
            ),
            if (esEmpaque) ...[
              const SizedBox(height: 8),
              TextField(
                controller: txtEmpaque,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Peso del ${_empaque(it).toLowerCase()} lleno (gramos)', suffixText: 'g'),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Si los dos pesos ya están bien, guarde sin cambiarlos: queda confirmado.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
              ),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.bold, fontSize: 12.5)),
              ),
          ])),
          actions: [
            TextButton(onPressed: guardando ? null : () => Navigator.pop(ctx, false), child: const Text('CANCELAR')),
            ElevatedButton(
              onPressed: guardando ? null : guardar,
              child: guardando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('GUARDAR'),
            ),
          ],
        );
      }),
    );
    txtUnidad.dispose();
    txtEmpaque.dispose();
    if (listo == true) await _cargar();
  }

  Future<void> _abrir(Map<String, dynamic> it) async {
    if (_grupoDe(_t(it['tipo'])) == 'ALTA') {
      final msg = await Navigator.of(context).push<String>(
          MaterialPageRoute(fullscreenDialog: true, builder: (_) => _AltaFaltante(item: it)));
      if (msg != null) {
        widget.notificar(msg, color: const Color(0xFF047857));
        await _cargar();
      }
      return;
    }
    if (_grupoDe(_t(it['tipo'])) == 'PESO') {
      await _resolverPeso(it);
    } else {
      await _resolverCodigo(it);
    }
  }

  Widget _chip(String clave, int n) {
    final sel = _grupo == clave;
    return ChoiceChip(
      label: Text('${_grupos[clave]} ($n)', style: TextStyle(fontSize: 12, fontWeight: sel ? FontWeight.bold : FontWeight.normal)),
      selected: sel,
      onSelected: (_) => setState(() {
        _grupo = clave;
        _mostrar = 40;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final conteo = <String, int>{'TODOS': _items.length, 'ALTA': 0, 'CODIGO': 0, 'EAN': 0, 'PESO': 0};
    for (final it in _items) {
      final g = _grupoDe(_t(it['tipo']));
      conteo[g] = (conteo[g] ?? 0) + 1;
    }
    final lista = _filtrados;
    final visibles = lista.take(_mostrar).toList();

    return _TarjetaMovil(
      borderColor: const Color(0xFFFDBA74),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.fact_check_outlined, color: Color(0xFFC2410C)),
          const SizedBox(width: 6),
          const Expanded(child: Text('PENDIENTES DE REVISIÓN', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
          IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.refresh), onPressed: _cargando ? null : _cargar),
        ]),
        const Text('Artículos que faltan en la maestra, códigos por escanear y pesos por revisar. Toque uno para resolverlo.',
            style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
        const SizedBox(height: 8),
        if (_cargando)
          const LinearProgressIndicator()
        else if (_error != null)
          Text('No se pudo leer la lista: $_error', style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)))
        else if (_items.isEmpty)
          const Text('No hay pendientes: la maestra está al día.', style: TextStyle(fontSize: 12, color: Color(0xFF047857)))
        else ...[
          Wrap(spacing: 6, runSpacing: 4, children: _grupos.keys.map((k) => _chip(k, conteo[k] ?? 0)).toList()),
          const SizedBox(height: 6),
          TextField(
            controller: _txtFiltro,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [UpperCaseTextFormatter()],
            onChanged: (_) => setState(() => _mostrar = 40),
            decoration: InputDecoration(
              isDense: true,
              labelText: 'Buscar SKU, nombre o marca',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: () async {
                  final c = await _escanear('Escanear SKU o código');
                  if (c != null) {
                    setState(() {
                      _txtFiltro.text = c;
                      _mostrar = 40;
                    });
                  }
                },
              ),
            ),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Solo productos con stock en bodega', style: TextStyle(fontSize: 12.5)),
            value: _soloConStock,
            onChanged: (v) => setState(() {
              _soloConStock = v;
              _mostrar = 40;
            }),
          ),
          Text('${lista.length} pendiente(s). Primero los códigos y los productos con más stock.',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
          const SizedBox(height: 4),
          ...visibles.map((it) {
            final tipo = _t(it['tipo']);
            final stock = _n(it['stock']);
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${_t(it['sku'])}  ·  ${_empaque(it)}', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                '${_t(it['descripcion'])}${stock > 0 ? '  ·  stock ${_miles(stock)}' : ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: _colorTipo(tipo).withAlpha(25), borderRadius: BorderRadius.circular(20)),
                child: Text(_etiquetaTipo(tipo),
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: _colorTipo(tipo))),
              ),
              onTap: () => _abrir(it),
              onLongPress: () => widget.abrirSku(_t(it['sku'])),
            );
          }),
          if (lista.length > visibles.length)
            TextButton(
              onPressed: () => setState(() => _mostrar += 40),
              child: Text('MOSTRAR MÁS (${lista.length - visibles.length} restantes)'),
            ),
          const Text('Mantenga presionado un SKU para abrir su ficha completa.',
              style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
        ],
      ]),
    );
  }
}

/// Alta de un artículo que falta en la maestra (script 127). Pantalla completa: unidad, display y caja master
/// con su código (o "no trae código") y sus unidades. Lo que anotó bodega en el Excel se puede usar con un toque.
class _AltaFaltante extends StatefulWidget {
  final Map<String, dynamic> item;
  const _AltaFaltante({required this.item});
  @override
  State<_AltaFaltante> createState() => _AltaFaltanteState();
}

class _AltaFaltanteState extends State<_AltaFaltante> {
  final _codUni = TextEditingController();
  final _codDisp = TextEditingController();
  final _unDisp = TextEditingController();
  final _codCaja = TextEditingController();
  final _unCaja = TextEditingController();
  bool _uniSinCod = false, _dispSinCod = false, _cajaSinCod = false;
  bool _guardando = false;
  String _aviso = '';
  final _ficha = _FichaProducto();   // script 144: ficha completa del producto

  Map<String, dynamic> get _it => widget.item;

  @override
  void initState() {
    super.initState();
    _ficha.prellenar(descripcion: _t(widget.item['descripcion']), marcaTxt: _t(widget.item['marca']));
  }
  Map<String, dynamic> get _bod => _it['bodega'] is Map ? Map<String, dynamic>.from(_it['bodega'] as Map) : {};
  String _t(dynamic v) => (v ?? '').toString().trim();

  @override
  void dispose() {
    for (final c in [_codUni, _codDisp, _unDisp, _codCaja, _unCaja]) {
      c.dispose();
    }
    _ficha.dispose();
    super.dispose();
  }

  bool _gtinValido(String c) {
    if (!RegExp(r'^[0-9]+$').hasMatch(c) || ![8, 12, 13, 14].contains(c.length)) return false;
    var suma = 0;
    final cuerpo = c.substring(0, c.length - 1);
    for (var i = 0; i < cuerpo.length; i++) {
      final d = int.parse(cuerpo[cuerpo.length - 1 - i]);
      suma += i % 2 == 0 ? d * 3 : d;
    }
    return (10 - suma % 10) % 10 == int.parse(c[c.length - 1]);
  }

  bool get _hayDatosBodega {
    final b = _bod;
    return ['unidad', 'display', 'un_display', 'caja', 'un_caja'].any((k) => _t(b[k]).isNotEmpty && _t(b[k]) != '-') ||
        _t(_it['codigo_ns']).isNotEmpty;
  }

  bool get _bodegaSinExistencia => _t(_bod['unidad']).toUpperCase() == 'S/E';

  String _resumenBodega() {
    final b = _bod;
    String v(String k) => _t(b[k]).isEmpty ? '—' : _t(b[k]);
    final partes = <String>[
      'Unidad ${v('unidad')}',
      'Display ${v('display')}${_t(b['un_display']).isNotEmpty ? ' × ${v('un_display')}' : ''}',
      'Caja ${v('caja')}${_t(b['un_caja']).isNotEmpty ? ' × ${v('un_caja')}' : ''}',
    ];
    if (_t(_it['codigo_ns']).isNotEmpty) partes.add('NetSuite unidad ${_t(_it['codigo_ns'])}');
    return partes.join('  ·  ');
  }

  /// S/C = sin código · S/D y =/U = no viene en display · S/E = sin existencia (no se completa nada)
  void _usarBodega() {
    final b = _bod;
    bool num(String s) => RegExp(r'^[0-9]+$').hasMatch(s);
    final u = _t(b['unidad']).toUpperCase();
    final d = _t(b['display']).toUpperCase(), ud = _t(b['un_display']);
    final c = _t(b['caja']).toUpperCase(), uc = _t(b['un_caja']);
    setState(() {
      if (num(u)) {
        _codUni.text = u;
      } else if (u == 'S/C') {
        _uniSinCod = true;
      } else if (_t(_it['codigo_ns']).isNotEmpty) {
        _codUni.text = _t(_it['codigo_ns']);
      }
      if (num(ud) && int.parse(ud) > 1) {
        _unDisp.text = ud;
        if (num(d)) _codDisp.text = d;
        if (d == 'S/C') _dispSinCod = true;
      }
      if (num(uc) && int.parse(uc) > 1) {
        _unCaja.text = uc;
        if (num(c)) _codCaja.text = c;
        if (c == 'S/C') _cajaSinCod = true;
      }
      _aviso = 'Revise contra el empaque: si algo no calza, escanee de nuevo.';
    });
  }

  Future<void> _escanear(TextEditingController c, String titulo) async {
    final cod = await showDialog<String>(context: context, builder: (_) => _DialogoEscanerVivo(titulo: titulo));
    if (cod != null && cod.trim().isNotEmpty && mounted) {
      setState(() => c.text = leerCodigoProducto(cod)['codigo']!.trim().toUpperCase());   // QR GS1 → solo el GTIN
    }
  }

  String? _validar() {
    // Lo escrito o pistoleado también: si es un QR GS1 queda solo el código del producto (sin lote ni fecha)
    for (final c in [_codUni, _codDisp, _codCaja]) {
      final limpio = leerCodigoProducto(c.text)['codigo']!.trim().toUpperCase();
      if (c.text.trim().isNotEmpty && limpio != c.text.trim().toUpperCase()) c.text = limpio;
    }
    final cu = _codUni.text.trim(), cd = _codDisp.text.trim(), cc = _codCaja.text.trim();
    final ud = int.tryParse(_unDisp.text.trim()) ?? 0, uc = int.tryParse(_unCaja.text.trim()) ?? 0;
    if (cu.isEmpty && !_uniSinCod) return 'Escanee el código de la unidad o marque "No trae código".';
    for (final e in [MapEntry('unidad', cu), MapEntry('display', cd), MapEntry('caja', cc)]) {
      if (e.value.isNotEmpty && RegExp(r'^[0-9]+$').hasMatch(e.value) && !_gtinValido(e.value)) {
        return 'El código de la ${e.key} (${e.value}) no es válido: vuelva a escanear.';
      }
    }
    if ((cd.isNotEmpty || _dispSinCod) && ud <= 1) return 'Indique cuántas unidades trae el display.';
    if (ud > 1 && cd.isEmpty && !_dispSinCod) return 'Escanee el código del display o marque "No trae código".';
    if ((cc.isNotEmpty || _cajaSinCod) && uc <= 1) return 'Indique cuántas unidades trae la caja master.';
    if (uc > 1 && cc.isEmpty && !_cajaSinCod) return 'Escanee el código de la caja o marque "No trae código".';
    if (ud > 1 && uc > 1 && uc <= ud) return 'La caja master debe traer más unidades que el display.';
    final cods = [cu, cd, cc].where((x) => x.isNotEmpty).toList();
    if (cods.toSet().length != cods.length) return 'Escaneó el mismo código en dos empaques: revise.';
    return _ficha.validar();
  }

  Future<void> _darDeAlta() async {
    final err = _validar();
    if (err != null) {
      setState(() => _aviso = err);
      return;
    }
    setState(() {
      _guardando = true;
      _aviso = '';
    });
    try {
      final ud = int.tryParse(_unDisp.text.trim()) ?? 0, uc = int.tryParse(_unCaja.text.trim()) ?? 0;
      final dynamic res = await supabase.rpc('wms_maestra_alta_faltante', params: {
        'p_sku': _t(_it['sku']),
        'p_cod_unidad': _uniSinCod ? '' : _codUni.text.trim(),
        'p_cod_display': ud > 1 ? (_dispSinCod ? '' : _codDisp.text.trim()) : null,
        'p_un_display': ud > 1 ? ud : null,
        'p_cod_caja': uc > 1 ? (_cajaSinCod ? '' : _codCaja.text.trim()) : null,
        'p_un_caja': uc > 1 ? uc : null,
        'p_usuario': (usuarioActivo?['usuario'] ?? 'APP_RF').toString(),
      });
      if (!mounted) return;
      var mensaje = res is Map ? _t(res['mensaje']) : 'Dado de alta.';
      // Ficha completa (nombre, marca, almacenamiento, farmacia, vencimiento, peso y medidas)
      try {
        await supabase.rpc('wms_maestra_completar_ficha', params: _ficha.parametros(_t(_it['sku']),
            (usuarioActivo?['usuario'] ?? 'APP_RF').toString(), [
          const MapEntry('UNIDAD', 1),
          if (ud > 1) MapEntry('DISPLAY', ud),
          if (uc > 1) MapEntry('CAJA_MASTER', uc),
        ]));
        mensaje = '$mensaje Ficha completa.';
      } catch (e) {
        mensaje = '$mensaje OJO: la ficha no se guardó (${(e is PostgrestException ? e.message : e.toString()).replaceFirst('WMS: ', '')}).';
      }
      if (!mounted) return;
      Navigator.pop(context, mensaje);
    } catch (e) {
      if (!mounted) return;
      final m = e is PostgrestException ? e.message : e.toString();
      setState(() {
        _guardando = false;
        _aviso = m.contains('wms_maestra_alta_faltante') && m.contains('find')
            ? 'Falta ejecutar el script 127 en Supabase.'
            : m.replaceFirst('WMS: ', '');
      });
    }
  }

  Future<void> _noHay() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('No hay en bodega'),
        content: Text('${_t(_it['sku'])} sale de la lista sin crearse en la maestra. Si después aparece, se agrega desde el PC.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCELAR')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('SACAR DE LA LISTA')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _guardando = true);
    try {
      final dynamic res = await supabase.rpc('wms_maestra_faltante_no_hay',
          params: {'p_sku': _t(_it['sku']), 'p_usuario': (usuarioActivo?['usuario'] ?? 'APP_RF').toString()});
      if (!mounted) return;
      Navigator.pop(context, res is Map ? _t(res['mensaje']) : 'Sacado de la lista.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _aviso = (e is PostgrestException ? e.message : e.toString()).replaceFirst('WMS: ', '');
      });
    }
  }

  InputDecoration _deco(String label, {Widget? suffix, bool enabled = true}) => InputDecoration(
        labelText: label,
        suffixIcon: suffix,
        filled: true,
        fillColor: enabled ? Colors.white : const Color(0xFFF1F5F9),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  Widget _bloque({required String titulo, required String ayuda, required TextEditingController cod,
      required bool sinCod, required ValueChanged<bool> alSinCod, TextEditingController? unidades}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(titulo, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
        Text(ayuda, style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
        const SizedBox(height: 8),
        if (unidades != null) ...[
          TextField(
            controller: unidades,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: _deco('Unidades que trae (vacío = no viene así)'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          controller: cod,
          enabled: !sinCod,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [UpperCaseTextFormatter()],
          decoration: _deco('Código de barras', enabled: !sinCod,
              suffix: IconButton(
                icon: const Icon(Icons.qr_code_scanner_rounded, color: Color(0xFF7C3AED)),
                onPressed: sinCod ? null : () => _escanear(cod, 'Escanear $titulo'.toLowerCase()),
              )),
        ),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: sinCod,
          title: const Text('No trae código de barras', style: TextStyle(fontSize: 12.5)),
          onChanged: (v) => setState(() {
            alSinCod(v == true);
            if (v == true) cod.clear();
          }),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    const morado = Color(0xFF7C3AED);
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Alta de ${_t(_it['sku'])}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          const Text('Falta en la maestra · sin esto no se puede contar', style: TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8))),
        ]),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Text(_t(_it['descripcion']), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            Text('${_t(_it['marca'])}  ·  stock NetSuite ${_t(_it['stock_ns'])} u.',
                style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
            if (_t(_it['que_falta']).contains('fecha corta'))
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Es la versión fecha corta de otro SKU (mismo producto físico).',
                    style: TextStyle(fontSize: 12, color: Color(0xFFC2410C), fontWeight: FontWeight.bold)),
              ),
            if (_hayDatosBodega) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFF5F3FF), borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFC4B5FD))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_bodegaSinExistencia ? 'Bodega anotó S/E: sin existencia física' : 'Lo que anotó bodega en el Excel',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: morado)),
                  const SizedBox(height: 2),
                  Text(_resumenBodega(), style: const TextStyle(fontSize: 12)),
                  if (!_bodegaSinExistencia)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(onPressed: _guardando ? null : _usarBodega,
                          icon: const Icon(Icons.download_done_rounded, size: 18), label: const Text('USAR LO QUE ANOTÓ BODEGA')),
                    ),
                ]),
              ),
            ],
            _ficha.seccion(alCambiar: () => setState(() {}), empaques: [
              const MapEntry('UNIDAD', 'Unidad'),
              if ((int.tryParse(_unDisp.text.trim()) ?? 0) > 1) MapEntry('DISPLAY', 'Display de ${_unDisp.text.trim()} u.'),
              if ((int.tryParse(_unCaja.text.trim()) ?? 0) > 1) MapEntry('CAJA_MASTER', 'Caja master de ${_unCaja.text.trim()} u.'),
            ]),
            const SizedBox(height: 12),
            _bloque(titulo: 'Unidad', ayuda: 'El producto suelto, como se vende.', cod: _codUni, sinCod: _uniSinCod,
                alSinCod: (v) => _uniSinCod = v),
            _bloque(titulo: 'Display', ayuda: 'Solo si viene en display (exhibidor). Si no, deje las unidades vacías.',
                cod: _codDisp, sinCod: _dispSinCod, alSinCod: (v) => _dispSinCod = v, unidades: _unDisp),
            _bloque(titulo: 'Caja master', ayuda: 'La caja de embarque con varias unidades o displays.',
                cod: _codCaja, sinCod: _cajaSinCod, alSinCod: (v) => _cajaSinCod = v, unidades: _unCaja),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_aviso.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(_aviso, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold,
                    color: _aviso.startsWith('Revise contra') ? const Color(0xFF7C3AED) : const Color(0xFFB91C1C))),
              ),
            Row(children: [
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton(
                    onPressed: _guardando ? null : _noHay,
                    child: const Text('NO HAY EN BODEGA', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: morado, foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: _guardando ? null : _darDeAlta,
                    icon: _guardando
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.add_task_rounded),
                    label: const Text('DAR DE ALTA', style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
