// ignore_for_file: invalid_use_of_protected_member
// Módulo 16: inventario general (conteo ciego).
// Parte de main.dart: métodos de la pantalla principal (_TerminalRfScreenState) movidos tal cual.
// Los datos (campos) de este módulo siguen declarados en main.dart.
part of '../main.dart';

extension _RfInventarioGeneral on _TerminalRfScreenState {
  Future<void> _cargarInvgen() async {
    if (_cargandoInvgen) return;
    setState(() => _cargandoInvgen = true);
    try {
      final res = await rpcLectura('wms_invgen_mis_tareas', {'p_bodega': bodegaActiva, 'p_usuario': _usuarioRf()});
      if (!mounted) return;
      final m = Map<String, dynamic>.from(res as Map);
      setState(() {
        _invgenEvento = m['evento'] == null ? null : Map<String, dynamic>.from(m['evento'] as Map);
        _invgenTareas = List<Map<String, dynamic>>.from((m['tareas'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)));
        if (_invgenTarea != null) {
          final id = _invgenTarea!['id'];
          final sigue = _invgenTareas.where((t) => t['id'] == id && t['estado'] == 'PENDIENTE');
          if (sigue.isEmpty) _invgenTarea = null;
        }
      });
    } catch (e, st) {
      registrarErrorApp('INVENTARIO_GENERAL', e, st);
      _notificar('No se pudo cargar el inventario general: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    } finally {
      if (mounted) setState(() => _cargandoInvgen = false);
    }
  }

  /// Nombre para mostrar: el código ESTANTE-GIWI se ve como «ESTANTERÍA» (el código que se escanea no cambia).
  String _invgenNombreUbic(dynamic u) => (u ?? '').toString().toUpperCase() == 'ESTANTE-GIWI' ? 'ESTANTERÍA' : (u ?? '').toString();

  String _invgenNombreTipo(String t) => t == 'ALTURA' ? 'Altura' : (t == 'PICKING' ? 'Picking' : 'Otras');

  Future<void> _abrirTareaInvgen(Map<String, dynamic> t, {bool validada = false}) async {
    if (t['estado'] != 'PENDIENTE') {
      _notificar('${t['conteo']} ya fue contado.', color: Colors.orange);
      return;
    }
    // Equipo por pasillo (script 163): al abrir la ubicación se TOMA, así otro del equipo no la cuenta a la vez.
    try {
      await supabase.rpc('wms_invgen_tomar', params: {'p_tarea': t['id'], 'p_usuario': _usuarioRf()});
    } catch (e) {
      // Las ubicaciones propias se abren igual que antes (sin el script 163, o sin señal: se guarda después).
      // Una del equipo solo se abre si se pudo tomar.
      if (t['compartida'] == true) {
        _notificar(_mensajeError(e), color: Colors.orange);
        _cargarInvgen();
        return;
      }
    }
    if (!mounted) return;
    final idT = (t['id'] as num).toInt();
    final miParte = _invgenMiParte(t);
    setState(() {
      _invgenTarea = t;
      _invgenUbicacionValidada = validada;
      _invgenOcupada = null;
      // Conteo en equipo (script 174): si ya guardé mi parte, vuelve a la pantalla para seguir o corregirla
      if (miParte != null && (_invgenBorradores[idT] ?? const []).isEmpty) {
        _invgenBorradores[idT] = List<Map<String, dynamic>>.from(
            ((miParte['lineas'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)));
      }
      _invgenBorradores.putIfAbsent(idT, () => []);
      _txtInvgenUbic.clear();
      _txtInvgenCodigo.clear();
    });
  }

  /// Escanear una ubicación desde la lista: abre su conteo ya validado.
  void _invgenBuscarUbicacionEscaneada(String raw) {
    final u = _normalizarRackOCodigo(raw.trim().replaceAll(RegExp(r'-+$'), ''));
    if (u.isEmpty) return;
    final t = _invgenTareas.where((x) => x['ubicacion'] == u && x['estado'] == 'PENDIENTE').toList();
    if (t.isEmpty) {
      final hecha = _invgenTareas.any((x) => x['ubicacion'] == u);
      if (hecha) {
        _notificar('$u ya fue contada por usted.', color: Colors.orange);
      } else {
        // No está entre las suyas: puede ser de otro contador o no estar registrada. El servidor decide.
        _invgenAgregarUbicacion(u);
      }
      return;
    }
    t.sort((a, b) => ((b['ronda'] as num?) ?? 1).compareTo((a['ronda'] as num?) ?? 1));
    _abrirTareaInvgen(t.first, validada: true);
  }

  /// Ubicación que no está en el inventario (o no está registrada en el WMS): se agrega y se cuenta.
  /// Devuelve {codigo, tipo} o null. [tipos] = clave → texto; el servidor valida el código.
  Future<Map<String, String>?> _dialogoUbicacionNueva(String codigo, Map<String, String> tipos, String tipoDefecto,
      {required String nombreInventario}) async {
    final txt = TextEditingController(text: codigo);
    String tipo = tipoDefecto;
    return showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
        title: const Text('Ubicación no está en su lista', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Si es un lugar real donde hay (o puede haber) mercadería y no está en el $nombreInventario, agréguelo y cuéntelo. '
              'Si ya es de otro contador, el sistema le avisará.',
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
          const SizedBox(height: 10),
          TextField(
            controller: txt,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [UpperCaseTextFormatter()],
            decoration: const InputDecoration(labelText: 'Ubicación', hintText: 'Ej: ZONA-ARENA-1', prefixIcon: Icon(Icons.place_outlined)),
          ),
          const SizedBox(height: 10),
          const Text('¿Cómo se cuenta?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final e in tipos.entries)
              ChoiceChip(label: Text(e.value, style: const TextStyle(fontSize: 11.5)), selected: tipo == e.key,
                  onSelected: (_) => setD(() => tipo = e.key)),
          ]),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCELAR')),
          ElevatedButton(
            onPressed: () {
              final c = txt.text.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '-').replaceAll(RegExp(r'-+$'), '');
              if (c.length < 2) return;
              Navigator.pop(ctx, {'codigo': c, 'tipo': tipo});
            },
            child: const Text('AGREGAR Y CONTAR'),
          ),
        ],
      )),
    );
  }

  String _tipoPorCodigo(String c, {String piso = 'OTRAS'}) {
    if (RegExp(r'^[A-Z]-\d{2}-01$').hasMatch(c) || c == 'FARMACIA' || c == 'ESTANTE-GIWI' || esUbicacionPickingPeru(c)) return 'PICKING';
    if (RegExp(r'^[A-Z]-\d{2}-\d{2}$').hasMatch(c)) return 'ALTURA';
    return piso;
  }

  Future<void> _invgenAgregarUbicacion([String codigo = '']) async {
    if (_invgenEvento == null) return;
    final r = await _dialogoUbicacionNueva(codigo, const {
      'OTRAS': 'Piso / zona (pallets)',
      'PICKING': 'Picking / estante (sin LPN)',
      'ALTURA': 'Rack en altura',
    }, _tipoPorCodigo(codigo), nombreInventario: 'inventario');
    if (r == null) return;
    try {
      final res = Map<String, dynamic>.from(await supabase.rpc('wms_invgen_agregar_ubicacion', params: {
        'p_bodega': bodegaActiva, 'p_ubicacion': r['codigo'], 'p_tipo': r['tipo'], 'p_usuario': _usuarioRf(),
      }) as Map);
      await _cargarInvgen();
      if (!mounted) return;
      final t = _invgenTareas.where((x) => x['id'] == res['id']).toList();
      _notificar(res['agregada'] == true
          ? '${res['ubicacion']} agregada al inventario${res['creada_en_maestra'] == true ? ' (nueva en el WMS)' : ''}. Cuéntela.'
          : '${res['ubicacion']} ya estaba en el inventario: ahora es suya.', color: const Color(0xFF047857));
      if (t.isNotEmpty) _abrirTareaInvgen(t.first, validada: true);
    } catch (e, st) {
      registrarErrorApp('INVENTARIO_GENERAL', e, st);
      final m = _mensajeError(e);
      _notificar(m.contains('wms_invgen_agregar_ubicacion') ? 'Falta actualizar el sistema (script 103).' : m,
          color: const Color(0xFFB91C1C));
    }
  }

  void _invgenValidarUbicacion(String raw) {
    final u = _normalizarRackOCodigo(raw);
    if (u.isEmpty || _invgenTarea == null) return;
    if (u == _invgenTarea!['ubicacion']) {
      setState(() {
        _invgenUbicacionValidada = true;
        _txtInvgenUbic.clear();
      });
    } else {
      _notificar('Escaneó $u, pero el conteo es de ${_invgenTarea!['ubicacion']}.', color: const Color(0xFFB91C1C));
    }
  }

  List<Map<String, dynamic>> get _invgenLineas =>
      _invgenTarea == null ? [] : (_invgenBorradores[(_invgenTarea!['id'] as num).toInt()] ?? []);

  /// Diálogo de cantidad: cajas + unidades sueltas (y lote / vencimiento / SKU cuando hace falta).
  Future<Map<String, dynamic>?> _invgenDialogoLinea({
    required String titulo,
    String? lpn,
    String? sku,
    String? descripcion,
    int multiplo = 1,
    String? lote,
    String? vencimiento,
    List<Map<String, dynamic>> lotesConocidos = const [],
    bool editarProducto = false,
    bool pedirMotivo = false,
  }) async {
    final txtSku = TextEditingController(text: sku ?? '');
    final txtLote = TextEditingController(text: lote ?? '');
    final txtVenc = TextEditingController(text: vencimiento ?? '');
    final txtCajas = TextEditingController();
    final txtSueltas = TextEditingController();
    final txtDetalle = TextEditingController();
    String? motivo;
    int mult = multiplo < 1 ? 1 : multiplo;
    String? descr = descripcion;
    return showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final cajas = int.tryParse(txtCajas.text.trim()) ?? 0;
        final sueltas = int.tryParse(txtSueltas.text.trim()) ?? 0;
        final total = cajas * mult + sueltas;
        return AlertDialog(
          title: Text(titulo, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (lpn != null) Text('LPN: $lpn', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              if (editarProducto)
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: txtSku,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [UpperCaseTextFormatter()],
                      decoration: const InputDecoration(labelText: 'SKU o código de barras *', isDense: true),
                      onSubmitted: (v) async {
                        final r = await _resolverSkuDesdeCodigoOGtin(v);
                        if (r['encontrado'] == true) {
                          setD(() {
                            txtSku.text = r['sku'].toString();
                            mult = (r['multiplo'] as num?)?.toInt() ?? 1;
                            descr = r['descripcion']?.toString();
                          });
                        }
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    onPressed: () async {
                      await _escanearParaCampo(txtSku, 'Escanear producto');
                      final r = await _resolverSkuDesdeCodigoOGtin(txtSku.text);
                      if (r['encontrado'] == true) {
                        setD(() {
                          txtSku.text = r['sku'].toString();
                          mult = (r['multiplo'] as num?)?.toInt() ?? 1;
                          descr = r['descripcion']?.toString();
                        });
                      }
                    },
                  ),
                ])
              else
                Text('SKU: ${sku ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              if (descr != null && descr!.isNotEmpty)
                Text(descr!, style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
              Text('Caja = $mult UN', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
              const SizedBox(height: 8),
              if (lotesConocidos.isNotEmpty)
                Wrap(spacing: 6, runSpacing: 4, children: lotesConocidos.map((l) {
                  final lt = (l['lote'] ?? '').toString();
                  return ActionChip(
                    label: Text(lt, style: const TextStyle(fontSize: 11)),
                    onPressed: () => setD(() {
                      txtLote.text = lt;
                      final v = (l['vencimiento'] ?? '').toString();
                      if (v.isNotEmpty) txtVenc.text = v;
                    }),
                  );
                }).toList()),
              TextField(
                controller: txtLote,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [UpperCaseTextFormatter()],
                decoration: const InputDecoration(labelText: 'Lote (vacío = S/L)', isDense: true),
              ),
              TextField(
                controller: txtVenc,
                decoration: const InputDecoration(labelText: 'Vencimiento (dd-mm-aaaa)', isDense: true),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: txtCajas,
                    autofocus: !editarProducto,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Cajas', isDense: true),
                    onChanged: (_) => setD(() {}),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: txtSueltas,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Unidades sueltas', isDense: true),
                    onChanged: (_) => setD(() {}),
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              Text('Total: $total UN', style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF1D4ED8))),
              if (pedirMotivo) ...[
                const SizedBox(height: 10),
                const Text('No estaba aquí según el WMS: indique el motivo.',
                    style: TextStyle(fontSize: 11, color: Color(0xFFB91C1C), fontWeight: FontWeight.bold)),
                DropdownButtonFormField<String>(
                  value: motivo,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Motivo *', isDense: true),
                  items: _TerminalRfScreenState._invgenMotivosHallazgo.map((m) => DropdownMenuItem(value: m, child: Text(m, style: const TextStyle(fontSize: 12)))).toList(),
                  onChanged: (v) => setD(() => motivo = v),
                ),
                if (motivo == 'Otro')
                  TextField(
                    controller: txtDetalle,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [UpperCaseTextFormatter()],
                    decoration: const InputDecoration(labelText: 'Detalle *', isDense: true),
                  ),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCELAR')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8), foregroundColor: Colors.white),
              onPressed: () {
                if (txtSku.text.trim().isEmpty) {
                  _notificar('Indique el SKU.', color: Colors.orange);
                  return;
                }
                if (total <= 0) {
                  _notificar('Ingrese cajas o unidades.', color: Colors.orange);
                  return;
                }
                if (pedirMotivo && (motivo == null || (motivo == 'Otro' && txtDetalle.text.trim().isEmpty))) {
                  _notificar('El motivo es obligatorio.', color: Colors.orange);
                  return;
                }
                Navigator.pop(ctx, {
                  'lpn': lpn,
                  'sku': txtSku.text.trim().toUpperCase(),
                  'descripcion': descr,
                  'lote': txtLote.text.trim().isEmpty ? 'S/L' : txtLote.text.trim().toUpperCase(),
                  'vencimiento': txtVenc.text.trim(),
                  'cajas': cajas,
                  'sueltas': sueltas,
                  'unidades': total,
                  'motivo': pedirMotivo ? (motivo == 'Otro' ? 'OTRO · ${txtDetalle.text.trim()}' : motivo) : null,
                });
              },
              child: const Text('AGREGAR'),
            ),
          ],
        );
      }),
    );
  }

  /// Altura / Otras: se escanea el LPN del pallet y se confirman las cajas.
  Future<void> _invgenAgregarLpn(String raw) async {
    final t = _invgenTarea;
    if (t == null) return;
    final lpn = raw.trim().toUpperCase();
    if (lpn.isEmpty) return;
    if (_invgenLineas.any((l) => (l['lpn'] ?? '') == lpn)) {
      _notificar('$lpn ya está en este conteo.', color: Colors.orange);
      return;
    }
    try {
      final info = Map<String, dynamic>.from(await rpcLectura('wms_invgen_lpn_info',
          {'p_evento': _invgenEvento?['id'], 'p_lpn': lpn, 'p_ubicacion': t['ubicacion']}) as Map);
      final conocido = info['conocido'] == true;
      final venc = (info['vencimiento'] ?? '').toString();
      final linea = await _invgenDialogoLinea(
        titulo: conocido ? 'Contar pallet' : 'LPN no registrado en el WMS',
        lpn: lpn,
        sku: info['sku']?.toString(),
        descripcion: info['descripcion']?.toString(),
        multiplo: (info['multiplo'] as num?)?.toInt() ?? 1,
        lote: info['lote']?.toString(),
        vencimiento: venc.length >= 10 ? '${venc.substring(8, 10)}-${venc.substring(5, 7)}-${venc.substring(0, 4)}' : venc,
        editarProducto: !conocido,
        pedirMotivo: info['en_ubicacion'] != true,
      );
      if (linea != null) setState(() => _invgenLineas.add(linea));
    } catch (e, st) {
      registrarErrorApp('INVENTARIO_GENERAL', e, st);
      _notificar('No se pudo leer el LPN: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    } finally {
      _txtInvgenCodigo.clear();
    }
  }

  /// Picking (y pallets sin LPN): se escanea el producto y se ingresa lote + cajas.
  Future<void> _invgenAgregarProducto(String raw, {bool sinLpn = false}) async {
    final t = _invgenTarea;
    if (t == null) return;
    String? sku;
    String? descr;
    int mult = 1;
    if (raw.trim().isNotEmpty) {
      final r = await _resolverSkuDesdeCodigoOGtin(raw);
      if (r['encontrado'] != true) {
        _notificar('No se encontró el producto ${raw.trim()} en la maestra.', color: const Color(0xFFB91C1C));
        _txtInvgenCodigo.clear();
        return;
      }
      sku = r['sku'].toString();
      descr = r['descripcion']?.toString();
      mult = (r['multiplo'] as num?)?.toInt() ?? 1;
    }
    try {
      List<Map<String, dynamic>> lotes = [];
      bool enUbic = false;
      if (sku != null) {
        final info = Map<String, dynamic>.from(await rpcLectura('wms_invgen_lotes_sku',
            {'p_evento': _invgenEvento?['id'], 'p_sku': sku, 'p_ubicacion': t['ubicacion']}) as Map);
        lotes = List<Map<String, dynamic>>.from((info['lotes'] as List? ?? const []).map((e) {
          final m = Map<String, dynamic>.from(e as Map);
          final v = (m['vencimiento'] ?? '').toString();
          if (v.length >= 10) m['vencimiento'] = '${v.substring(8, 10)}-${v.substring(5, 7)}-${v.substring(0, 4)}';
          return m;
        }));
        enUbic = info['en_ubicacion'] == true;
      }
      final linea = await _invgenDialogoLinea(
        titulo: sinLpn ? 'Pallet / producto sin LPN' : 'Contar producto',
        sku: sku,
        descripcion: descr,
        multiplo: mult,
        lotesConocidos: lotes,
        lote: lotes.length == 1 ? lotes.first['lote']?.toString() : null,
        vencimiento: lotes.length == 1 ? lotes.first['vencimiento']?.toString() : null,
        editarProducto: sku == null,
        pedirMotivo: sku == null || !enUbic,
      );
      if (linea != null) setState(() => _invgenLineas.add(linea));
    } catch (e, st) {
      registrarErrorApp('INVENTARIO_GENERAL', e, st);
      _notificar('No se pudo leer el producto: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    } finally {
      _txtInvgenCodigo.clear();
    }
  }

  /// Caja y display del SKU según la maestra (misma regla del servidor: fila CAJA o la de mayor múltiplo).
  Future<Map<String, int>> _invgenEmpaque(String sku) async {
    int caja = 1, display = 0;
    try {
      final filas = await supabase.from('maestra_sku').select('multiplo, unidad_medida, activo').eq('sku', sku);
      int maxMult = 1;
      int? cajaUm;
      int? disp;
      for (final f in filas) {
        if (f['activo'] == false) continue;
        final m = ((f['multiplo'] as num?) ?? 1).toInt();
        final um = (f['unidad_medida'] ?? '').toString().trim().toUpperCase().replaceAll(' ', '_');
        if (m > maxMult) maxMult = m;
        if (const ['CAJA', 'CAJA_MASTER', 'MASTER', 'CJ'].contains(um) && m > (cajaUm ?? 0)) cajaUm = m;
        if (um.contains('DISPLAY') && m > 1 && m > (disp ?? 0)) disp = m;
      }
      caja = cajaUm ?? maxMult;
      if (disp != null && disp < caja) display = disp;
    } catch (_) {}
    return {'caja': caja < 1 ? 1 : caja, 'display': display};
  }

  /// Conteo CIEGO: el operador ingresa lo que ve (LPN, SKU, lote, vencimiento, cajas / display / unidades).
  /// El sistema no muestra qué había en la ubicación; solo completa la descripción y el empaque del SKU.
  /// Sugerencias de SKU mientras se escribe el producto (de la maestra; el conteo sigue ciego).
  Future<List<Map<String, dynamic>>> _invgenSugerirProductos(String q) async {
    final t = q.replaceAll(RegExp(r'[,()%*]'), ' ').trim();
    if (t.length < 3) return [];
    final res = await supabase
        .from('maestra_sku')
        .select('sku, descripcion, codigo_barras, activo')
        .or('sku.ilike.%$t%,descripcion.ilike.%$t%,codigo_barras.ilike.%$t%')
        .limit(20);
    final vistos = <String>{};
    final out = <Map<String, dynamic>>[];
    // primero los que empiezan con lo escrito
    final filas = List<Map<String, dynamic>>.from(res)..sort((a, b) {
        final pa = (a['sku'] ?? '').toString().toUpperCase().startsWith(t) ? 0 : 1;
        final pb = (b['sku'] ?? '').toString().toUpperCase().startsWith(t) ? 0 : 1;
        return pa != pb ? pa - pb : (a['sku'] ?? '').toString().compareTo((b['sku'] ?? '').toString());
      });
    for (final f in filas) {
      if (f['activo'] == false) continue;
      final sku = (f['sku'] ?? '').toString().toUpperCase();
      if (sku.isEmpty || !vistos.add(sku)) continue;
      out.add({'sku': sku, 'descripcion': f['descripcion']});
    }
    return out;
  }

  /// Sugerencias de SKU mientras se escribe en "Escanear LPN o producto" (pausa de 300 ms; gana la última búsqueda).
  void _invgenSugerirCodigo(String v) {
    _invgenSugTimer?.cancel();
    final q = v.trim().toUpperCase();
    // un LPN, un SSCC o un código de barras escaneado no piden sugerencias
    if (q.length < 3 || q.startsWith('LPN') || q.startsWith('SSCC') || RegExp(r'^\d{8,}$').hasMatch(q)) {
      if (_invgenSugCodigo.isNotEmpty) setState(() => _invgenSugCodigo = []);
      return;
    }
    _invgenSugTimer = Timer(const Duration(milliseconds: 300), () async {
      try {
        final r = await _invgenSugerirProductos(q);
        if (!mounted || _txtInvgenCodigo.text.trim().toUpperCase() != q) return;
        setState(() {
          _invgenSugCodigo = r.take(8).toList();
          _invgenSugQuery = q;
        });
      } catch (_) {
        // sin sugerencias se sigue con Enter / escáner
      }
    });
  }

  Widget _invgenListaSugCodigo() {
    final q = _txtInvgenCodigo.text.trim().toUpperCase();
    if (_invgenSugCodigo.isEmpty || q != _invgenSugQuery) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFC7D2FE)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(children: [
        for (final s in _invgenSugCodigo)
          InkWell(
            onTap: () {
              final sku = (s['sku'] ?? '').toString();
              _invgenSugTimer?.cancel();
              setState(() => _invgenSugCodigo = []);
              FocusScope.of(context).unfocus();
              _invgenDialogoCiego(sku: sku);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(children: [
                const Icon(Icons.inventory_2_outlined, size: 18, color: Color(0xFF4338CA)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${s['sku']}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E1B4B))),
                    TextSpan(text: '  ${s['descripcion'] ?? ''}', style: const TextStyle(color: Color(0xFF64748B))),
                  ]), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                ),
              ]),
            ),
          ),
      ]),
    );
  }

  /// [editar] = índice de una línea ya ingresada para corregirla antes de guardar el conteo.
  Future<void> _invgenDialogoCiego({String? codigo, String sku = '', String lpn = '', int? editar}) async {
    final t = _invgenTarea;
    if (t == null) return;
    final esPicking = t['tipo'] == 'PICKING';
    _invgenSugTimer?.cancel();
    _invgenSugCodigo = [];
    _txtInvgenCodigo.clear();
    final enEdicion = editar != null && editar >= 0 && editar < _invgenLineas.length ? _invgenLineas[editar] : null;
    final res = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PantallaConteoCiego(
        ubicacion: '${t['ubicacion']}',
        subtitulo: '${t['conteo'] ?? ''} · ${esPicking ? 'Picking' : 'Pallet'} · conteo ciego',
        color: const Color(0xFF4338CA),
        pideLpn: true,
        etiquetaLpn: esPicking ? 'LPN (si tiene)' : 'LPN del pallet (vacío = sin etiqueta)',
        codigoInicial: codigo ?? '',
        skuInicial: sku,
        lpnInicial: lpn,
        lineaInicial: enEdicion,
        sugerirProductos: _invgenSugerirProductos,
        // la línea que se está editando no cuenta como repetida
        lpnRepetido: (lpn, sku, lote) => _invgenLineas.any((l) => !identical(l, enEdicion) &&
            (l['lpn'] ?? '') == lpn && (l['sku'] ?? '') == sku && (l['lote'] ?? '') == lote),
        escanear: (campo, titulo) => _escanearParaCampo(campo, titulo),
        buscarProducto: (v) async {
          try {
            final r = await _resolverSkuDesdeCodigoOGtin(v);
            if (r['encontrado'] != true) return {'aviso': '$v no está en la maestra. Revise el código.'};
            final sku = r['sku'].toString();
            final emp = await _invgenEmpaque(sku);
            return {'sku': sku, 'descripcion': r['descripcion']?.toString(), 'caja': emp['caja'], 'display': emp['display']};
          } catch (e, st) {
            registrarErrorApp('INVENTARIO_GENERAL', e, st);
            return {'aviso': 'No se pudo buscar el producto: ${_mensajeError(e)}'};
          }
        },
      ),
    ));
    if (res != null && mounted) {
      // una línea por lote (la pantalla permite 2, 3 o 4 lotes sin salir)
      final nuevas = List<Map<String, dynamic>>.from(((res['lineas'] as List?) ?? [res]).map((e) => Map<String, dynamic>.from(e as Map)));
      for (final l in nuevas) {
        l['motivo'] = enEdicion?['motivo'];
      }
      setState(() {
        _invgenOcupada = true;
        final lineas = _invgenLineas;
        final i = enEdicion == null ? -1 : lineas.indexWhere((l) => identical(l, enEdicion));
        if (i >= 0) {
          lineas.removeAt(i);
          lineas.insertAll(i, nuevas);
        } else {
          lineas.addAll(nuevas);
        }
      });
    }
  }

  Future<void> _invgenProcesarCodigo(String raw) async {
    final t = _invgenTarea;
    if (t == null || raw.trim().isEmpty) return;
    final c = raw.trim().toUpperCase();
    if (t['tipo'] != 'PICKING' && (c.startsWith('LPN') || c.startsWith('SSCC'))) {
      await _invgenAgregarLpn(c);
    } else if (t['tipo'] != 'PICKING') {
      // En altura se espera un LPN: si escanean un producto, se cuenta como pallet sin LPN
      await _invgenAgregarProducto(c, sinLpn: true);
    } else {
      await _invgenAgregarProducto(c);
    }
  }

  // ---------------------------------------------------------------- conteo en equipo (script 174)
  // Estantería, Farmacia, BE, MK y Merma: varias personas cuentan la misma ubicación; cada una guarda su parte y
  // cualquiera la cierra sumando todo.
  bool _invgenEsZonaCompartida(Map<String, dynamic>? t) => t != null && t['zona_compartida'] == true;

  List<Map<String, dynamic>> _invgenPartes(Map<String, dynamic> t) =>
      List<Map<String, dynamic>>.from(((t['partes'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)));

  Map<String, dynamic>? _invgenMiParte(Map<String, dynamic> t) {
    final yo = _usuarioRf().toUpperCase();
    for (final p in _invgenPartes(t)) {
      if ((p['usuario'] ?? '').toString().toUpperCase() == yo) return p;
    }
    return null;
  }

  List<Map<String, dynamic>> _invgenPartesOtros(Map<String, dynamic> t) {
    final yo = _usuarioRf().toUpperCase();
    return _invgenPartes(t).where((p) => (p['usuario'] ?? '').toString().toUpperCase() != yo).toList();
  }

  List<Map<String, dynamic>> _invgenLineasParaEnviar(List<Map<String, dynamic>> lineas) => lineas
      .map((l) => <String, dynamic>{
            'lpn': l['lpn'], 'sku': l['sku'], 'lote': l['lote'], 'vencimiento': l['vencimiento'],
            'cajas': l['cajas'], 'sueltas': l['sueltas'], 'motivo': l['motivo'],
            'unidades': l['unidades'], 'detalle_cant': l['detalle_cant'],
          })
      .toList();

  String _invgenErrorPartes(Object e) {
    final m = _mensajeError(e);
    return m.contains('wms_invgen_parte') ? 'Falta actualizar el sistema (script 174).' : m;
  }

  /// Guarda MI parte: la ubicación sigue abierta para el resto del equipo.
  Future<void> _invgenGuardarParte() async {
    final t = _invgenTarea;
    if (t == null || _guardandoInvgen) return;
    final lineas = _invgenLineas;
    setState(() => _guardandoInvgen = true);
    try {
      final res = Map<String, dynamic>.from(await supabase.rpc('wms_invgen_parte_guardar', params: {
        'p_tarea': t['id'], 'p_lineas': _invgenLineasParaEnviar(lineas), 'p_usuario': _usuarioRf(),
      }) as Map);
      _invgenBorradores.remove((t['id'] as num).toInt());
      _notificar('Su parte de ${t['ubicacion']} quedó guardada (${res['unidades'] ?? 0} UN). '
          'La ubicación sigue abierta para el equipo.', color: const Color(0xFF047857));
      setState(() => _invgenTarea = null);
      await _cargarInvgen();
    } catch (e, st) {
      registrarErrorApp('INVENTARIO_GENERAL', e, st);
      _notificar('No se guardó su parte: ${_invgenErrorPartes(e)}', color: const Color(0xFFB91C1C));
    } finally {
      if (mounted) setState(() => _guardandoInvgen = false);
    }
  }

  /// Cierra la ubicación sumando las partes de todos (incluida la mía de esta pantalla).
  Future<void> _invgenCerrarCompartida({required bool vacia}) async {
    final t = _invgenTarea;
    if (t == null || _guardandoInvgen) return;
    final lineas = vacia ? <Map<String, dynamic>>[] : _invgenLineas;
    final otros = _invgenPartesOtros(t);
    if (vacia && otros.isNotEmpty) {
      _notificar('${otros.map((p) => p['usuario']).join(', ')} ya guardó su parte: no está vacía. Ciérrela sumando las partes.',
          color: Colors.orange);
      return;
    }
    final mias = lineas.fold<int>(0, (s, l) => s + ((l['unidades'] as num?) ?? 0).toInt());
    final total = mias + otros.fold<int>(0, (s, p) => s + ((p['unidades'] as num?) ?? 0).toInt());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(vacia ? '${t['ubicacion']} VACÍA' : 'Cerrar ${t['ubicacion']}'),
        content: Text(vacia
            ? 'Confirma que la ubicación ${t['ubicacion']} está físicamente vacía.'
            : 'Se suman las partes del equipo:\n'
                '${otros.map((p) => '· ${p['usuario']}: ${p['unidades'] ?? 0} UN').join('\n')}${otros.isEmpty ? '' : '\n'}'
                '· Usted: $mias UN\n\nTotal: $total UN. Confirme que todos terminaron: una vez cerrada no se puede modificar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('REVISAR')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('CERRAR UBICACIÓN'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _guardandoInvgen = true);
    try {
      final res = Map<String, dynamic>.from(await supabase.rpc('wms_invgen_parte_cerrar', params: {
        'p_tarea': t['id'], 'p_lineas': _invgenLineasParaEnviar(lineas), 'p_usuario': _usuarioRf(),
      }) as Map);
      _invgenBorradores.remove((t['id'] as num).toInt());
      _notificar(
          res['estado'] == 'RECONTEO'
              ? '${res['conteo']} cerrado. Control Stock revisará ${t['ubicacion']}.'
              : '${res['conteo']} cerrado: ${t['ubicacion']} lista.',
          color: const Color(0xFF047857));
      setState(() => _invgenTarea = null);
      await _cargarInvgen();
    } catch (e, st) {
      registrarErrorApp('INVENTARIO_GENERAL', e, st);
      _notificar('No se cerró: ${_invgenErrorPartes(e)}', color: const Color(0xFFB91C1C));
    } finally {
      if (mounted) setState(() => _guardandoInvgen = false);
    }
  }

  Future<void> _invgenGuardar({required bool vacia}) async {
    final t = _invgenTarea;
    if (t == null || _guardandoInvgen) return;
    if (_invgenEsZonaCompartida(t)) {
      if (!_invgenUbicacionValidada) {
        _notificar('Primero escanee la ubicación ${t['ubicacion']}.', color: Colors.orange);
        return;
      }
      return _invgenCerrarCompartida(vacia: vacia);
    }
    if (!_invgenUbicacionValidada) {
      _notificar('Primero escanee la ubicación ${t['ubicacion']}.', color: Colors.orange);
      return;
    }
    final lineas = _invgenLineas;
    if (!vacia && lineas.isEmpty) {
      _notificar('Agregue lo contado o marque la ubicación como VACÍA.', color: Colors.orange);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(vacia ? '${t['ubicacion']} VACÍA' : 'Guardar conteo ${t['conteo']}'),
        content: Text(vacia
            ? 'Confirma que la ubicación ${t['ubicacion']} está físicamente vacía.'
            : '${lineas.length} línea(s), ${lineas.fold<int>(0, (s, l) => s + ((l['unidades'] as num?) ?? 0).toInt())} UN en total. '
                'Una vez guardado no se puede modificar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('REVISAR')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('CONFIRMAR'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _guardandoInvgen = true);
    try {
      final res = Map<String, dynamic>.from(await supabase.rpc('wms_invgen_registrar', params: {
        'p_tarea': t['id'],
        'p_lineas': vacia
            ? []
            : lineas.map((l) => {
                  'lpn': l['lpn'], 'sku': l['sku'], 'lote': l['lote'], 'vencimiento': l['vencimiento'],
                  'cajas': l['cajas'], 'sueltas': l['sueltas'], 'motivo': l['motivo'],
                }).toList(),
        'p_vacia': vacia,
        'p_usuario': _usuarioRf(),
      }) as Map);
      _invgenBorradores.remove((t['id'] as num).toInt());
      final recuento = res['estado'] == 'RECONTEO';
      _notificar(
          recuento
              ? '${res['conteo']} guardado. El supervisor revisará ${t['ubicacion']}.'
              : '${res['conteo']} guardado: ${t['ubicacion']} lista.',
          color: const Color(0xFF047857));
      setState(() => _invgenTarea = null);
      await _cargarInvgen();
    } catch (e, st) {
      registrarErrorApp('INVENTARIO_GENERAL', e, st);
      _notificar('No se guardó: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    } finally {
      if (mounted) setState(() => _guardandoInvgen = false);
    }
  }

  /// Doble toque en la lista = la ubicación está VACÍA, sin entrar a su pantalla. Se guarda a los 4 segundos
/// salvo que toque DESHACER.
  Future<void> _invgenVaciaRapida(Map<String, dynamic> t) async {
    final id = (t['id'] as num).toInt();
    if (t['estado'] != 'PENDIENTE' || _guardandoInvgen || _invgenVaciasEnEspera.contains(id)) return;
    if ((_invgenBorradores[id] ?? const []).isNotEmpty) {
      _notificar('${t['ubicacion']} ya tiene líneas ingresadas: ábrala para guardarla.', color: Colors.orange);
      return;
    }
    if ((t['en_uso_por'] ?? '').toString().isNotEmpty) {
      _notificar('${t['ubicacion']} la está contando ${t['en_uso_por']}.', color: Colors.orange);
      return;
    }
    final compartida = _invgenEsZonaCompartida(t);
    if (compartida && _invgenPartes(t).isNotEmpty) {
      _notificar('${_invgenPartes(t).map((p) => p['usuario']).join(', ')} ya guardó su parte de ${t['ubicacion']}: ábrala para cerrarla.',
          color: Colors.orange);
      return;
    }
    try {   // equipo por pasillo (script 163): tomarla primero
      await supabase.rpc('wms_invgen_tomar', params: {'p_tarea': id, 'p_usuario': _usuarioRf()});
    } catch (e) {
      if (t['compartida'] == true) {
        _notificar(_mensajeError(e), color: Colors.orange);
        _cargarInvgen();
        return;
      }
    }
    if (!mounted) return;
    var deshacer = false, cerrado = false;
    setState(() => _invgenVaciasEnEspera.add(id));
    // Un aviso con botón (DESHACER) no se cierra solo en el Flutter actual: quedaba esperando para siempre.
    // El plazo lo lleva un reloj propio; si toca otra ubicación, el aviso anterior se cierra y esa se guarda.
    final mensajero = ScaffoldMessenger.of(context);
    mensajero.hideCurrentSnackBar();
    final aviso = mensajero.showSnackBar(SnackBar(
      content: Text('${t['ubicacion']} se guarda como VACÍA', style: const TextStyle(fontWeight: FontWeight.bold)),
      duration: const Duration(seconds: 4),
      backgroundColor: const Color(0xFF334155),
      action: SnackBarAction(label: 'DESHACER', textColor: const Color(0xFFFDE68A), onPressed: () => deshacer = true),
    ));
    aviso.closed.then((_) => cerrado = true);
    await Future.any([aviso.closed, Future.delayed(const Duration(seconds: 4))]);
    if (!cerrado && !deshacer) mensajero.hideCurrentSnackBar();
    if (!mounted) return;
    setState(() => _invgenVaciasEnEspera.remove(id));
    if (deshacer) {
      _notificar('${t['ubicacion']}: no se guardó.', color: const Color(0xFF475569));
      return;
    }
    try {
      final res = Map<String, dynamic>.from(compartida
          ? await supabase.rpc('wms_invgen_parte_cerrar', params: {'p_tarea': id, 'p_lineas': [], 'p_usuario': _usuarioRf()}) as Map
          : await supabase.rpc('wms_invgen_registrar', params: {
              'p_tarea': id, 'p_lineas': [], 'p_vacia': true, 'p_usuario': _usuarioRf(),
            }) as Map);
      _invgenBorradores.remove(id);
      _notificar(res['estado'] == 'RECONTEO'
              ? '${res['conteo'] ?? t['conteo']} guardado VACÍA. El supervisor revisará ${t['ubicacion']}.'
              : '${t['ubicacion']} guardada VACÍA.',
          color: const Color(0xFF047857));
      await _cargarInvgen();
    } catch (e, st) {
      registrarErrorApp('INVENTARIO_GENERAL', e, st);
      _notificar('No se guardó ${t['ubicacion']}: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    }
  }

  /// Escribir la ubicación completa la confirma sola (sin Enter).
  void _invgenUbicacionEscrita(String v, {required bool enLista}) {
    final u = _normalizarRackOCodigo(v.trim());
    if (u.isEmpty) return;
    if (enLista) {
      final hay = _invgenTareas.any((x) => x['ubicacion'] == u && x['estado'] == 'PENDIENTE');
      if (hay) {
        _invgenBuscarUbicacionEscaneada(u);
        _txtInvgenUbic.clear();
      }
    } else if (_invgenTarea != null && u == _invgenTarea!['ubicacion']) {
      _invgenValidarUbicacion(u);
    }
  }

  Widget _construirVistaInventarioGeneral() {
    if (_invgenTarea != null) return _construirConteoInvgen();
    final total = _invgenTareas.length;
    final hechas = _invgenTareas.where((t) => t['estado'] != 'PENDIENTE').length;
    final reconteos = _invgenTareas.where((t) => t['estado'] == 'PENDIENTE' && ((t['ronda'] as num?) ?? 1) > 1).length;
    final lista = _invgenTareas
        .where((t) => _invgenVerHechas ? t['estado'] != 'PENDIENTE' : t['estado'] == 'PENDIENTE')
        .where((t) => _invgenFiltroTipo == 'TODAS' || t['tipo'] == _invgenFiltroTipo)
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 86),
      children: [
        _TarjetaMovil(
          borderColor: const Color(0xFFA5B4FC),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('INVENTARIO GENERAL', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF3730A3))),
                  Text(_invgenEvento == null ? 'Sin inventario en conteo' : '${_invgenEvento!['codigo']}${_invgenEvento!['nombre'] != null ? ' · ${_invgenEvento!['nombre']}' : ''}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                ]),
              ),
              IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.sync, size: 20), onPressed: _cargarInvgen),
            ]),
            if (_invgenEvento != null) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: total == 0 ? 0 : hechas / total, minHeight: 10,
                  backgroundColor: const Color(0xFFE0E7FF), color: const Color(0xFF4F46E5)),
              ),
              const SizedBox(height: 4),
              Text('Contadas $hechas de $total · faltan ${total - hechas}${reconteos > 0 ? ' · $reconteos reconteo(s)' : ''}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              const Text('Doble toque en una ubicación de la lista = VACÍA, sin entrar.',
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
              const SizedBox(height: 10),
              TextField(
                controller: _txtInvgenUbic,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [UbicacionRackInputFormatter()],
                decoration: InputDecoration(
                  labelText: 'Escanear ubicación para contarla',
                  prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.camera_alt_outlined),
                    onPressed: () async {
                      await _escanearParaCampo(_txtInvgenUbic, 'Escanear ubicación');
                      _invgenBuscarUbicacionEscaneada(_txtInvgenUbic.text);
                      _txtInvgenUbic.clear();
                    },
                  ),
                ),
                onChanged: (v) => _invgenUbicacionEscrita(v, enLista: true),
                onSubmitted: (v) {
                  _invgenBuscarUbicacionEscaneada(v);
                  _txtInvgenUbic.clear();
                },
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _invgenAgregarUbicacion(),
                  icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                  label: const Text('UBICACIÓN QUE NO ESTÁ EN LA LISTA', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
              Wrap(spacing: 6, children: [
                for (final f in ['TODAS', 'ALTURA', 'PICKING', 'OTRAS'])
                  ChoiceChip(
                    label: Text(f == 'TODAS' ? 'Todas' : _invgenNombreTipo(f), style: const TextStyle(fontSize: 11)),
                    selected: _invgenFiltroTipo == f,
                    onSelected: (_) => setState(() => _invgenFiltroTipo = f),
                  ),
                FilterChip(
                  label: const Text('Ver contadas', style: TextStyle(fontSize: 11)),
                  selected: _invgenVerHechas,
                  onSelected: (v) => setState(() => _invgenVerHechas = v),
                ),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: 10),
        if (_cargandoInvgen) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        if (!_cargandoInvgen && _invgenEvento == null)
          const _TarjetaMovil(
            child: Text('No hay un inventario general en conteo en esta bodega. Se inicia desde el PC (Inventario general › Fotografiar WMS).',
                style: TextStyle(color: Color(0xFF475569))),
          ),
        if (!_cargandoInvgen && _invgenEvento != null && lista.isEmpty)
          _TarjetaMovil(
            child: Text(_invgenVerHechas ? 'Aún no ha contado ubicaciones.' : '¡Terminó! No le quedan ubicaciones por contar.',
                style: const TextStyle(color: Color(0xFF475569))),
          ),
        if (!_cargandoInvgen && lista.isNotEmpty)
          ...lista.map((t) {
            final ronda = ((t['ronda'] as num?) ?? 1).toInt();
            final pend = t['estado'] == 'PENDIENTE';
            final enCurso = (_invgenBorradores[(t['id'] as num).toInt()] ?? const []).isNotEmpty;
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              color: !pend ? const Color(0xFFF0FDF4) : (ronda > 1 ? const Color(0xFFFFF7ED) : Colors.white),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: !pend ? const Color(0xFF86EFAC) : (ronda > 1 ? const Color(0xFFFB923C) : const Color(0xFFCBD5E1))),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: pend ? () => _abrirTareaInvgen(t) : null,
                // doble toque = VACÍA sin entrar (se puede deshacer unos segundos)
                onDoubleTap: pend ? () => _invgenVaciaRapida(t) : null,
                child: ListTile(
                dense: true,
                leading: Icon(
                  !pend ? Icons.check_circle_rounded : (t['tipo'] == 'PICKING' ? Icons.shopping_basket_outlined : Icons.view_in_ar_outlined),
                  color: !pend ? const Color(0xFF16A34A) : const Color(0xFF4F46E5)),
                title: Text(_invgenNombreUbic(t['ubicacion']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                subtitle: Text(
                  '${t['conteo']} · ${_invgenNombreTipo((t['tipo'] ?? '').toString())}'
                  '${ronda > 1 ? ' · RECONTEO $ronda' : ''}'
                  '${!pend ? (t['resultado'] == 'VACIA' ? ' · VACÍA' : ' · contada') : ''}'
                  '${enCurso ? ' · en curso' : ''}'
                  '${_invgenVaciasEnEspera.contains((t['id'] as num).toInt()) ? ' · guardando VACÍA…' : ''}'
                  '${pend && (t['en_uso_por'] ?? '').toString().isNotEmpty ? ' · EN USO POR ${t['en_uso_por']}' : (pend && _invgenEsZonaCompartida(t) ? (_invgenPartes(t).isEmpty ? ' · conteo en equipo' : ' · partes: ${_invgenPartes(t).map((p) => '${p['usuario']} ${p['unidades'] ?? 0} UN').join(', ')}') : (pend && t['compartida'] == true ? ' · equipo' : ''))}',
                  style: TextStyle(fontSize: 11, color: ronda > 1 && pend ? const Color(0xFFC2410C) : const Color(0xFF475569),
                      fontWeight: ronda > 1 ? FontWeight.bold : FontWeight.normal),
                ),
                trailing: pend ? const Icon(Icons.chevron_right_rounded) : null,
              ),
              ),
            );
          }),
      ],
    );
  }

  Widget _construirConteoInvgen() {
    final t = _invgenTarea!;
    final esPicking = t['tipo'] == 'PICKING';
    final ronda = ((t['ronda'] as num?) ?? 1).toInt();
    final lineas = _invgenLineas;
    final totalUn = lineas.fold<int>(0, (s, l) => s + ((l['unidades'] as num?) ?? 0).toInt());
    final zonaEquipo = _invgenEsZonaCompartida(t);
    final otros = zonaEquipo ? _invgenPartesOtros(t) : <Map<String, dynamic>>[];
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 86),
      children: [
        _TarjetaMovil(
          borderColor: const Color(0xFFA5B4FC),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconButton(
                tooltip: 'Volver a la lista (lo ingresado queda guardado aquí)',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => setState(() => _invgenTarea = null),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_invgenNombreUbic(t['ubicacion']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: Color(0xFF1E1B4B))),
                  Text('${t['conteo']} · ${_invgenNombreTipo((t['tipo'] ?? '').toString())}${ronda > 1 ? ' · RECONTEO $ronda' : ''}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                          color: ronda > 1 ? const Color(0xFFC2410C) : const Color(0xFF64748B))),
                ]),
              ),
            ]),
            const SizedBox(height: 8),
            if (!_invgenUbicacionValidada) ...[
              const Text('1. Escanee la etiqueta de la ubicación para confirmar que está en el lugar correcto.',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
              TextField(
                controller: _txtInvgenUbic,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [UbicacionRackInputFormatter()],
                decoration: InputDecoration(
                  labelText: 'Ubicación',
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.camera_alt_outlined),
                    onPressed: () async {
                      await _escanearParaCampo(_txtInvgenUbic, 'Escanear ubicación');
                      _invgenValidarUbicacion(_txtInvgenUbic.text);
                    },
                  ),
                ),
                onChanged: (v) => _invgenUbicacionEscrita(v, enLista: false),
                onSubmitted: _invgenValidarUbicacion,
              ),
            ] else ...[
              const Row(children: [
                Icon(Icons.verified_rounded, color: Color(0xFF16A34A), size: 18),
                SizedBox(width: 6),
                Text('Ubicación confirmada', style: TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.bold, fontSize: 12)),
              ]),
              const SizedBox(height: 8),
              // Sin el paso VACÍA / OCUPADA: se pasa directo a escanear (VACÍA = botón de abajo o doble toque en la lista)
              ...[
                Text(esPicking
                    ? '2. Agregue cada producto: SKU, lote, vencimiento y cantidad.'
                    : '2. Agregue cada pallet: LPN, SKU, lote, vencimiento y cantidad.',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF334155))),
                TextField(
                  controller: _txtInvgenCodigo,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()],
                  decoration: InputDecoration(
                    labelText: 'Escanear LPN o producto para agregar',
                    prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.camera_alt_outlined),
                      onPressed: () async {
                        await _escanearParaCampo(_txtInvgenCodigo, 'Escanear LPN o producto');
                        if (_txtInvgenCodigo.text.trim().isNotEmpty) await _invgenDialogoCiego(codigo: _txtInvgenCodigo.text);
                      },
                    ),
                  ),
                  // un LPN completo (LPN-123456) o un SSCC de 18 dígitos abre solo, sin Enter
                  onChanged: (v) {
                    final c = v.trim().toUpperCase();
                    if (RegExp(r'^LPN-?\d{6}$').hasMatch(c) || RegExp(r'^\d{18}$').hasMatch(c)) {
                      _invgenDialogoCiego(codigo: c);
                    } else {
                      _invgenSugerirCodigo(c);   // mientras se escribe salen los SKU parecidos
                    }
                  },
                  onSubmitted: (v) {
                    if (v.trim().isNotEmpty) _invgenDialogoCiego(codigo: v);
                  },
                ),
                _invgenListaSugCodigo(),
                const SizedBox(height: 8),
                // Sin botón "Agregar": se escanea y se abre de una (también para un segundo SKU en la ubicación)
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4338CA), foregroundColor: Colors.white),
                    onPressed: () async {
                      _txtInvgenCodigo.clear();
                      await _escanearParaCampo(_txtInvgenCodigo, esPicking ? 'Escanear producto' : 'Escanear LPN o producto');
                      if (_txtInvgenCodigo.text.trim().isNotEmpty) await _invgenDialogoCiego(codigo: _txtInvgenCodigo.text);
                    },
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: Text(esPicking ? 'ESCANEAR PRODUCTO' : 'ESCANEAR PALLET / PRODUCTO',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('Un LPN completo se abre solo. Sin código de barras: escriba el SKU o parte del nombre y toque la sugerencia (o presione Enter).',
                      style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                ),
                if (lineas.isEmpty && otros.isEmpty) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    height: 42,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF475569)),
                      onPressed: _guardandoInvgen ? null : () => _invgenGuardar(vacia: true),
                      icon: const Icon(Icons.check_box_outline_blank_rounded, size: 18),
                      label: const Text('LA UBICACIÓN ESTÁ VACÍA', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ],
            ],
          ]),
        ),
        const SizedBox(height: 10),
        if (zonaEquipo)
          _TarjetaMovil(
            borderColor: const Color(0xFF99F6E4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Icons.groups_rounded, color: Color(0xFF0F766E), size: 20),
                SizedBox(width: 6),
                Text('CONTEO EN EQUIPO', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF0F766E))),
              ]),
              const SizedBox(height: 4),
              const Text('Varias personas cuentan esta ubicación. Cada uno guarda SU PARTE; cuando todos terminen, '
                  'cualquiera la cierra y el WMS suma todo.', style: TextStyle(fontSize: 11.5, color: Color(0xFF334155))),
              const SizedBox(height: 6),
              if (otros.isEmpty)
                const Text('Nadie más ha guardado su parte todavía.', style: TextStyle(fontSize: 11.5, color: Colors.grey))
              else
                ...otros.map((p) => Text('· ${p['usuario']}: ${p['unidades'] ?? 0} UN (${p['lineas_n'] ?? 0} línea(s))',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
              if (_invgenUbicacionValidada && lineas.isEmpty && otros.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
                    onPressed: _guardandoInvgen ? null : () => _invgenCerrarCompartida(vacia: false),
                    icon: const Icon(Icons.done_all_rounded),
                    label: const Text('CERRAR UBICACIÓN CON LAS PARTES', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _cargandoInvgen ? null : () async {
                    await _cargarInvgen();
                    final id = t['id'];
                    final nueva = _invgenTareas.where((x) => x['id'] == id);
                    if (mounted && nueva.isNotEmpty && _invgenTarea != null) setState(() => _invgenTarea = nueva.first);
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Ver partes al día'),
                ),
              ),
            ]),
          ),
        if (zonaEquipo) const SizedBox(height: 10),
        if (_invgenUbicacionValidada && lineas.isNotEmpty)
          _TarjetaMovil(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CONTADO EN ${t['ubicacion']}: ${lineas.length} línea(s) · $totalUn UN',
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
              const SizedBox(height: 6),
              if (lineas.isEmpty)
                const Text('Nada ingresado todavía.', style: TextStyle(color: Colors.grey, fontSize: 12)),
              ...lineas.asMap().entries.map((en) {
                final l = en.value;
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(10, 6, 0, 6),
                  decoration: BoxDecoration(
                    color: l['motivo'] != null ? const Color(0xFFFEF2F2) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: l['motivo'] != null ? const Color(0xFFFCA5A5) : const Color(0xFFE2E8F0)),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: InkWell(
                      // tocar la línea = corregirla antes de guardar el conteo
                      onTap: _guardandoInvgen ? null : () => _invgenDialogoCiego(editar: en.key),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${l['lpn'] != null ? '${l['lpn']} · ' : ''}${l['sku']}',
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                        Text('Lote ${l['lote']}${(l['vencimiento'] ?? '').toString().isNotEmpty ? ' · Vence ${l['vencimiento']}' : ''}',
                            style: const TextStyle(fontSize: 11)),
                        Text(l['detalle_cant']?.toString() ?? '${l['cajas']} cajas + ${l['sueltas']} sueltas = ${l['unidades']} UN',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8))),
                        if (l['motivo'] != null)
                          Text('Hallazgo: ${l['motivo']}', style: const TextStyle(fontSize: 10.5, color: Color(0xFFB91C1C))),
                      ]),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Corregir esta línea',
                      icon: const Icon(Icons.edit_outlined, color: Color(0xFF475569), size: 20),
                      onPressed: _guardandoInvgen ? null : () => _invgenDialogoCiego(editar: en.key),
                    ),
                    if (l['lpn'] != null)
                      IconButton(
                        tooltip: 'Otro lote de este pallet (mismo SKU y LPN)',
                        icon: const Icon(Icons.library_add_rounded, color: Color(0xFF4338CA), size: 20),
                        onPressed: () => _invgenDialogoCiego(sku: (l['sku'] ?? '').toString(), lpn: l['lpn'].toString()),
                      ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFB91C1C), size: 20),
                      onPressed: () => setState(() => lineas.removeAt(en.key)),
                    ),
                  ]),
                );
              }),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
                  onPressed: _guardandoInvgen || lineas.isEmpty ? null : () => _invgenGuardar(vacia: false),
                  icon: _guardandoInvgen
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.save_rounded),
                  label: Text(zonaEquipo ? 'CERRAR UBICACIÓN (SUMA TODO)' : 'GUARDAR CONTEO',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              if (zonaEquipo) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF0F766E),
                        side: const BorderSide(color: Color(0xFF0F766E))),
                    onPressed: _guardandoInvgen ? null : _invgenGuardarParte,
                    icon: const Icon(Icons.save_as_outlined),
                    label: const Text('GUARDAR MI PARTE (SIGUE ABIERTA)', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ]),
          ),
      ],
    );
  }
}
