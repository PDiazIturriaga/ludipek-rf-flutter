// ignore_for_file: invalid_use_of_protected_member
// Módulos 18 y 19: inventario por sede (Perú y Concepción).
// Parte de main.dart: métodos de la pantalla principal (_TerminalRfScreenState) movidos tal cual.
// Los datos (campos) de este módulo siguen declarados en main.dart.
part of '../main.dart';

extension _RfInventarioSede on _TerminalRfScreenState {
  String get _invNombre => _invPre == 'cc' ? 'Concepción' : 'Perú';

  String get _invTag => _invPre == 'cc' ? 'INVENTARIO_CCP' : 'INVENTARIO_PERU';

  String _peNombreTipo(String t) => t == 'ALTURA' ? 'Altura' : (t == 'PICKING' ? 'Picking' : 'Piso');

  Future<void> _cargarPeru() async {
    if (_cargandoPe) return;
    setState(() => _cargandoPe = true);
    try {
      final res = await rpcLectura('${_invPre}_mis_tareas', {'p_usuario': _usuarioRf()});
      if (!mounted) return;
      final m = Map<String, dynamic>.from(res as Map);
      setState(() {
        _peEvento = m['evento'] == null ? null : Map<String, dynamic>.from(m['evento'] as Map);
        _peTareas = List<Map<String, dynamic>>.from((m['tareas'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)));
        if (_peTarea != null) {
          final id = _peTarea!['id'];
          if (!_peTareas.any((t) => t['id'] == id && t['estado'] == 'PENDIENTE')) _peTarea = null;
        }
      });
    } catch (e, st) {
      registrarErrorApp(_invTag, e, st);
      _notificar('No se pudo cargar el inventario: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    } finally {
      if (mounted) setState(() => _cargandoPe = false);
    }
  }

  void _peAbrirTarea(Map<String, dynamic> t, {bool validada = false}) {
    if (t['estado'] != 'PENDIENTE') {
      _notificar('${t['conteo']} ya fue contado.', color: Colors.orange);
      return;
    }
    setState(() {
      _peTarea = t;
      _peUbicacionValidada = validada;
      _peOcupada = null;
      _peBorradores.putIfAbsent((t['id'] as num).toInt(), () => []);
      _txtPeUbic.clear();
      _txtPeCodigo.clear();
    });
  }

  String _peNormalizarUbicacion(String raw) {
    final s = raw.trim().toUpperCase().replaceAll(RegExp(r'-+$'), '');
    if (s.isEmpty) return '';
    if (_peTareas.any((t) => t['ubicacion'] == s)) return s;
    // Misma ubicación escrita con o sin guiones (ej. A0102 = A-01-02)
    final sinGuiones = s.replaceAll('-', '');
    for (final t in _peTareas) {
      final u = (t['ubicacion'] ?? '').toString();
      if (u.replaceAll('-', '') == sinGuiones) return u;
    }
    return _normalizarRackOCodigo(s);
  }

  void _peBuscarUbicacionEscaneada(String raw) {
    final u = _peNormalizarUbicacion(raw);
    if (u.isEmpty) return;
    final t = _peTareas.where((x) => x['ubicacion'] == u && x['estado'] == 'PENDIENTE').toList();
    if (t.isEmpty) {
      final hecha = _peTareas.any((x) => x['ubicacion'] == u);
      if (hecha) {
        _notificar('$u ya fue contada por usted.', color: Colors.orange);
      } else {
        _peAgregarUbicacion(u);
      }
      return;
    }
    t.sort((a, b) => ((b['ronda'] as num?) ?? 1).compareTo((a['ronda'] as num?) ?? 1));
    _peAbrirTarea(t.first, validada: true);
  }

  Future<void> _peAgregarUbicacion([String codigo = '']) async {
    if (_peEvento == null) return;
    final r = await _dialogoUbicacionNueva(codigo, const {
      'PISO': 'Piso / zona',
      'PICKING': 'Picking / estante',
      'ALTURA': 'Rack en altura',
    }, _tipoPorCodigo(codigo, piso: 'PISO'), nombreInventario: 'inventario de $_invNombre');
    if (r == null) return;
    try {
      final res = Map<String, dynamic>.from(await supabase.rpc('${_invPre}_agregar_ubicacion', params: {
        'p_ubicacion': r['codigo'], 'p_tipo': r['tipo'], 'p_usuario': _usuarioRf(),
      }) as Map);
      await _cargarPeru();
      if (!mounted) return;
      final t = _peTareas.where((x) => x['id'] == res['id']).toList();
      _notificar(res['agregada'] == true
          ? '${res['ubicacion']} agregada al inventario. Cuéntela.'
          : '${res['ubicacion']} ya estaba en el inventario: ahora es suya.', color: const Color(0xFF047857));
      if (t.isNotEmpty) _peAbrirTarea(t.first, validada: true);
    } catch (e, st) {
      registrarErrorApp(_invTag, e, st);
      final m = _mensajeError(e);
      _notificar(m.contains('_agregar_ubicacion') ? 'Falta actualizar el sistema (script 103).' : m, color: const Color(0xFFB91C1C));
    }
  }

  void _peValidarUbicacion(String raw) {
    final u = _peNormalizarUbicacion(raw);
    if (u.isEmpty || _peTarea == null) return;
    if (u == _peTarea!['ubicacion']) {
      setState(() {
        _peUbicacionValidada = true;
        _txtPeUbic.clear();
      });
    } else {
      _notificar('Escaneó $u, pero el conteo es de ${_peTarea!['ubicacion']}.', color: const Color(0xFFB91C1C));
    }
  }

  List<Map<String, dynamic>> get _peLineas =>
      _peTarea == null ? [] : (_peBorradores[(_peTarea!['id'] as num).toInt()] ?? []);

  /// Busca el producto por etiqueta propia (SKU), código de barras o parte de la descripción.
  /// Uno exacto: ese. Varios: el contador elige. Ninguno: se puede contar como SKU nuevo (se revisa en el PC).
  Future<Map<String, dynamic>?> _peResolverProducto(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) return null;
    final res = List<Map<String, dynamic>>.from(((await rpcLectura('${_invPre}_buscar_sku', {'p_texto': q})) as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map)));
    final exactos = res.where((r) => r['exacto'] == true).toList();
    if (exactos.length == 1) return exactos.first;
    if (!mounted) return null;
    if (res.isEmpty) {
      final seguir = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Producto no encontrado', style: TextStyle(fontWeight: FontWeight.bold)),
          content: Text('"${q.toUpperCase()}" no está en la maestra de $_invNombre.\n\n'
              'Si es un código de la caja, cuéntelo igual: quedará marcado como SKU nuevo para revisarlo en el PC.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCELAR')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('CONTAR COMO SKU NUEVO')),
          ],
        ),
      );
      if (seguir != true) return null;
      return {'sku': q.toUpperCase(), 'descripcion': 'NO ESTÁ EN LA MAESTRA DE ${_invNombre.toUpperCase()}', 'multiplo': 1, 'nuevo': true};
    }
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Elija el producto (${res.length})', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        children: res.map((r) => SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, r),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r['sku']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
            Text('${r['descripcion'] ?? ''} · caja ${r['multiplo'] ?? 1} UN',
                style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
          ]),
        )).toList(),
      ),
    );
  }

  /// Conteo CIEGO: el contador ingresa lo que ve (SKU, lote, vencimiento, cajas y unidades).
  /// El sistema no muestra qué había ni los lotes esperados; solo completa la descripción y la caja del SKU.
  Future<void> _peDialogoCiego({String? codigo, String sku = ''}) async {
    final t = _peTarea;
    if (t == null) return;
    _txtPeCodigo.clear();
    final linea = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PantallaConteoCiego(
        ubicacion: '${t['ubicacion']}',
        subtitulo: '${t['conteo'] ?? ''} · ${_peNombreTipo((t['tipo'] ?? '').toString())} · conteo ciego',
        color: const Color(0xFFB91C1C),
        codigoInicial: codigo ?? '',
        skuInicial: sku,
        escanear: (campo, titulo) => _escanearParaCampo(campo, titulo),
        buscarProducto: (v) async {
          try {
            final r = await _peResolverProducto(v);
            if (r == null) return {'aviso': ''};
            return {'sku': r['sku'].toString(), 'descripcion': r['descripcion']?.toString(),
                    'caja': (r['multiplo'] as num?)?.toInt() ?? 1, 'display': 0, 'nuevo': r['nuevo'] == true};
          } catch (e, st) {
            registrarErrorApp(_invTag, e, st);
            return {'aviso': 'No se pudo buscar el producto: ${_mensajeError(e)}'};
          }
        },
      ),
    ));
    if (linea != null && mounted) {
      // una línea por lote (la pantalla permite varios lotes sin salir)
      final nuevas = List<Map<String, dynamic>>.from(((linea['lineas'] as List?) ?? [linea]).map((e) => Map<String, dynamic>.from(e as Map)));
      for (final l in nuevas) {
        l['multiplo'] = l['caja'];
      }
      setState(() {
        _peOcupada = true;
        _peLineas.addAll(nuevas);
      });
    }
  }

  Future<void> _peGuardar({required bool vacia}) async {
    final t = _peTarea;
    if (t == null || _guardandoPe) return;
    if (!_peUbicacionValidada) {
      _notificar('Primero escanee la ubicación ${t['ubicacion']}.', color: Colors.orange);
      return;
    }
    final lineas = _peLineas;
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
    setState(() => _guardandoPe = true);
    try {
      final res = Map<String, dynamic>.from(await supabase.rpc('${_invPre}_registrar', params: {
        'p_tarea': t['id'],
        'p_lineas': vacia
            ? []
            : lineas.map((l) => {
                  'sku': l['sku'], 'lote': l['lote'], 'vencimiento': l['vencimiento'],
                  'cajas': l['cajas'], 'sueltas': l['sueltas'], 'multiplo': l['multiplo'],
                }).toList(),
        'p_vacia': vacia,
        'p_usuario': _usuarioRf(),
      }) as Map);
      _peBorradores.remove((t['id'] as num).toInt());
      _notificar('${res['conteo']} guardado. Pegue el cartel INVENTARIADO en ${t['ubicacion']} y anote ${res['conteo']}.',
          color: const Color(0xFF047857));
      setState(() => _peTarea = null);
      await _cargarPeru();
    } catch (e, st) {
      registrarErrorApp(_invTag, e, st);
      _notificar('No se guardó: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    } finally {
      if (mounted) setState(() => _guardandoPe = false);
    }
  }

  Widget _construirVistaPeru() {
    if (_peTarea != null) return _construirConteoPeru();
    final total = _peTareas.length;
    final hechas = _peTareas.where((t) => t['estado'] != 'PENDIENTE').length;
    final reconteos = _peTareas.where((t) => t['estado'] == 'PENDIENTE' && ((t['ronda'] as num?) ?? 1) > 1).length;
    final lista = _peTareas.where((t) => _peVerHechas ? t['estado'] != 'PENDIENTE' : t['estado'] == 'PENDIENTE').toList();
    return RefreshIndicator(
      onRefresh: _cargarPeru,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 40),
        children: [
          _TarjetaMovil(
            borderColor: const Color(0xFFFCA5A5),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('INVENTARIO ${_invNombre.toUpperCase()}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF991B1B))),
              Text(_peEvento == null ? 'Sin inventario en conteo'
                  : '${_peEvento!['codigo']}${_peEvento!['nombre'] != null ? ' · ${_peEvento!['nombre']}' : ''}',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
              if (_peEvento != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                      value: total == 0 ? 0 : hechas / total, minHeight: 10,
                      backgroundColor: const Color(0xFFFEE2E2), color: const Color(0xFFDC2626)),
                ),
                const SizedBox(height: 4),
                Text('Contadas $hechas de $total · faltan ${total - hechas}${reconteos > 0 ? ' · $reconteos reconteo(s)' : ''}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                TextField(
                  controller: _txtPeUbic,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UbicacionRackInputFormatter()],
                  decoration: InputDecoration(
                    labelText: 'Escanear ubicación para contarla',
                    prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.camera_alt_outlined),
                      onPressed: () async {
                        await _escanearParaCampo(_txtPeUbic, 'Escanear ubicación');
                        _peBuscarUbicacionEscaneada(_txtPeUbic.text);
                        _txtPeUbic.clear();
                      },
                    ),
                  ),
                  onSubmitted: (v) {
                    _peBuscarUbicacionEscaneada(v);
                    _txtPeUbic.clear();
                  },
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _peAgregarUbicacion(),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                    label: const Text('UBICACIÓN QUE NO ESTÁ EN LA LISTA', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ),
                FilterChip(
                  label: const Text('Ver contadas', style: TextStyle(fontSize: 11)),
                  selected: _peVerHechas,
                  onSelected: (v) => setState(() => _peVerHechas = v),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 10),
          if (_cargandoPe) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
          if (!_cargandoPe && _peEvento == null)
            _TarjetaMovil(
              child: Text('No hay un inventario de $_invNombre en conteo. Se inicia desde el PC (Preparación › Generar tareas de conteo).',
                  style: const TextStyle(color: Color(0xFF475569))),
            ),
          if (!_cargandoPe && _peEvento != null && lista.isEmpty)
            _TarjetaMovil(
              child: Text(_peVerHechas ? 'Aún no ha contado ubicaciones.'
                  : (total == 0 ? 'No tiene ubicaciones asignadas. Pida al supervisor que le asigne un pasillo.'
                      : '¡Terminó! No le quedan ubicaciones por contar.'),
                  style: const TextStyle(color: Color(0xFF475569))),
            ),
          if (!_cargandoPe && lista.isNotEmpty)
            ...lista.map((t) {
              final ronda = ((t['ronda'] as num?) ?? 1).toInt();
              final pend = t['estado'] == 'PENDIENTE';
              final enCurso = (_peBorradores[(t['id'] as num).toInt()] ?? const []).isNotEmpty;
              return Card(
                margin: const EdgeInsets.only(bottom: 6),
                color: !pend ? const Color(0xFFF0FDF4) : (ronda > 1 ? const Color(0xFFFFF7ED) : Colors.white),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: !pend ? const Color(0xFF86EFAC) : (ronda > 1 ? const Color(0xFFFB923C) : const Color(0xFFCBD5E1))),
                ),
                child: ListTile(
                  dense: true,
                  onTap: pend ? () => _peAbrirTarea(t) : null,
                  leading: Icon(!pend ? Icons.check_circle_rounded : Icons.location_on_outlined,
                      color: !pend ? const Color(0xFF16A34A) : const Color(0xFFDC2626)),
                  title: Text('${t['ubicacion']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                  subtitle: Text(
                    '${t['conteo']} · ${_peNombreTipo((t['tipo'] ?? '').toString())}'
                    '${ronda > 1 ? ' · RECONTEO $ronda' : ''}'
                    '${!pend ? (t['resultado'] == 'VACIA' ? ' · VACÍA' : ' · contada') : ''}'
                    '${enCurso ? ' · en curso' : ''}',
                    style: TextStyle(fontSize: 11, color: ronda > 1 && pend ? const Color(0xFFC2410C) : const Color(0xFF475569),
                        fontWeight: ronda > 1 ? FontWeight.bold : FontWeight.normal),
                  ),
                  trailing: pend ? const Icon(Icons.chevron_right_rounded) : null,
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _construirConteoPeru() {
    final t = _peTarea!;
    final ronda = ((t['ronda'] as num?) ?? 1).toInt();
    final lineas = _peLineas;
    final totalUn = lineas.fold<int>(0, (s, l) => s + ((l['unidades'] as num?) ?? 0).toInt());
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 40),
      children: [
        _TarjetaMovil(
          borderColor: const Color(0xFFFCA5A5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconButton(
                tooltip: 'Volver a la lista (lo ingresado queda guardado aquí)',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => setState(() => _peTarea = null),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${t['ubicacion']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: Color(0xFF450A0A))),
                  Text('${t['conteo']} · ${_peNombreTipo((t['tipo'] ?? '').toString())}${ronda > 1 ? ' · RECONTEO $ronda' : ''}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                          color: ronda > 1 ? const Color(0xFFC2410C) : const Color(0xFF64748B))),
                ]),
              ),
            ]),
            if (ronda > 1 && (t['motivo'] ?? '').toString().isNotEmpty)
              Text('${t['motivo']}: cuente TODO lo que hay en la ubicación.',
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFFC2410C), fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (!_peUbicacionValidada) ...[
              const Text('1. Escanee la etiqueta de la ubicación para confirmar que está en el lugar correcto.',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
              TextField(
                controller: _txtPeUbic,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [UbicacionRackInputFormatter()],
                decoration: InputDecoration(
                  labelText: 'Ubicación',
                  prefixIcon: const Icon(Icons.location_on_outlined),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.camera_alt_outlined),
                    onPressed: () async {
                      await _escanearParaCampo(_txtPeUbic, 'Escanear ubicación');
                      _peValidarUbicacion(_txtPeUbic.text);
                    },
                  ),
                ),
                onSubmitted: _peValidarUbicacion,
              ),
            ] else ...[
              const Row(children: [
                Icon(Icons.verified_rounded, color: Color(0xFF16A34A), size: 18),
                SizedBox(width: 6),
                Text('Ubicación confirmada', style: TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.bold, fontSize: 12)),
              ]),
              const SizedBox(height: 6),
              if (_peOcupada == null && lineas.isEmpty) ...[
                const Text('2. ¿Cómo está la ubicación?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFF450A0A))),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: SizedBox(
                      height: 56,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF475569)),
                        onPressed: _guardandoPe ? null : () => _peGuardar(vacia: true),
                        icon: const Icon(Icons.check_box_outline_blank_rounded),
                        label: const Text('VACÍA', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 56,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), foregroundColor: Colors.white),
                        onPressed: () {
                          setState(() => _peOcupada = true);
                          _peDialogoCiego();
                        },
                        icon: const Icon(Icons.inventory_2_rounded),
                        label: const Text('OCUPADA', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
                ]),
              ] else ...[
                const Text('2. Agregue cada producto: SKU, lote, vencimiento y cantidad.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF334155))),
                TextField(
                  controller: _txtPeCodigo,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()],
                  decoration: InputDecoration(
                    labelText: 'Escanear producto para agregar',
                    prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.camera_alt_outlined),
                      onPressed: () async {
                        await _escanearParaCampo(_txtPeCodigo, 'Escanear producto');
                        if (_txtPeCodigo.text.trim().isNotEmpty) await _peDialogoCiego(codigo: _txtPeCodigo.text);
                      },
                    ),
                  ),
                  onSubmitted: (v) => _peDialogoCiego(codigo: v),
                ),
                const SizedBox(height: 8),
                // Igual que el inventario general: se escanea y se abre de una (también para otro SKU en la ubicación)
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), foregroundColor: Colors.white),
                    onPressed: () async {
                      _txtPeCodigo.clear();
                      await _escanearParaCampo(_txtPeCodigo, 'Escanear producto');
                      if (_txtPeCodigo.text.trim().isNotEmpty) await _peDialogoCiego(codigo: _txtPeCodigo.text);
                    },
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('ESCANEAR PRODUCTO', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('Sin código de barras: escriba el SKU o la descripción arriba y presione Enter.',
                      style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                ),
                if (lineas.isEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() => _peOcupada = null),
                      child: const Text('← Volver a elegir VACÍA u OCUPADA', style: TextStyle(fontSize: 12)),
                    ),
                  ),
              ],
            ],
          ]),
        ),
        const SizedBox(height: 10),
        if (_peUbicacionValidada && (_peOcupada == true || lineas.isNotEmpty))
          _TarjetaMovil(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CONTADO EN ${t['ubicacion']}: ${lineas.length} línea(s) · $totalUn UN',
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
              const SizedBox(height: 6),
              if (lineas.isEmpty) const Text('Nada ingresado todavía.', style: TextStyle(color: Colors.grey, fontSize: 12)),
              ...lineas.asMap().entries.map((en) {
                final l = en.value;
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(10, 6, 0, 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${l['sku']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                        if ((l['descripcion'] ?? '').toString().isNotEmpty)
                          Text('${l['descripcion']}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
                        Text('Lote ${l['lote']}${(l['vencimiento'] ?? '').toString().isNotEmpty ? ' · Vence ${l['vencimiento']}' : ''}',
                            style: const TextStyle(fontSize: 11)),
                        Text(l['detalle_cant']?.toString() ?? '${l['cajas']} cajas + ${l['sueltas']} sueltas = ${l['unidades']} UN',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8))),
                      ]),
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
                  onPressed: _guardandoPe || lineas.isEmpty ? null : () => _peGuardar(vacia: false),
                  icon: _guardandoPe
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.save_rounded),
                  label: const Text('GUARDAR CONTEO', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ]),
          ),
      ],
    );
  }
}
