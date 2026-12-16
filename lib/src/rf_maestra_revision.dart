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
    if (tipo == 'CODIGO_IMPOSIBLE' || tipo == 'CODIGO_DUDOSO') return 'CODIGO';
    if (tipo == 'SIN_EAN') return 'EAN';
    return 'PESO';
  }

  String _etiquetaTipo(String tipo) {
    switch (tipo) {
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
      case 'CODIGO':
        return const Color(0xFFB91C1C);
      case 'EAN':
        return const Color(0xFFC2410C);
    }
    return const Color(0xFF1D4ED8);
  }

  String _empaque(Map<String, dynamic> it) {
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
    return cod.trim().toUpperCase();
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
          final cod = txt.text.trim().toUpperCase();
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
    final conteo = <String, int>{'TODOS': _items.length, 'CODIGO': 0, 'EAN': 0, 'PESO': 0};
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
        const Text('Códigos por escanear y pesos por revisar en la maestra. Toque uno para resolverlo.',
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
