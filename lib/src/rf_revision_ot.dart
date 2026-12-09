// ignore_for_file: invalid_use_of_protected_member
// Módulo 20: revisión de pallets de la OT (packing) en Santiago, antes de enviar a Concepción.
// Revisión CIEGA: el operador no ve qué dice el sistema; escanea cada producto del pallet y anota
// cajas, lote y vencimiento. El servidor compara con las cajas pickeadas (script 101) y deja la
// revisión como CONFORME o CON DIFERENCIAS. No bloquea la carga; las diferencias se corrigen en el PC.
// Los datos (campos) de este módulo están declarados en main.dart.
part of '../main.dart';

extension _RfRevisionOt on _TerminalRfScreenState {
  // ------------------------------------------------------------------ datos
  Future<void> _revCargarOts() async {
    if (_revCargando) return;
    setState(() => _revCargando = true);
    try {
      final res = await rpcLectura('wms_ot_revision_ots', {'p_bodega': bodegaActiva});
      if (!mounted) return;
      setState(() => _revOts = List<Map<String, dynamic>>.from(
          (res as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map))));
    } catch (e, st) {
      registrarErrorApp('REVISION_OT', e, st);
      _notificar('No se pudieron cargar las OT: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    } finally {
      if (mounted) setState(() => _revCargando = false);
    }
  }

  Future<void> _revAbrirOt(Map<String, dynamic> ot) async {
    setState(() {
      _revOt = ot;
      _revPallets = [];
      _revLpn = null;
      _revResultado = null;
      _revCargando = true;
    });
    try {
      final res = await rpcLectura('wms_ot_revision_pallets', {'p_orden_id': ot['orden_id']});
      if (!mounted) return;
      setState(() => _revPallets = List<Map<String, dynamic>>.from(
          (res as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map))));
    } catch (e, st) {
      registrarErrorApp('REVISION_OT', e, st);
      _notificar('No se pudieron cargar los pallets: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    } finally {
      if (mounted) setState(() => _revCargando = false);
    }
  }

  void _revEmpezar(String lpn, {required bool sorteado}) {
    final l = lpn.trim().toUpperCase();
    final p = _revPallets.where((x) => (x['lpn'] ?? '').toString().toUpperCase() == l).toList();
    if (p.isEmpty) {
      _notificar('El LPN $l no es un pallet cerrado de la ${_revOt?['numero_ot']}.', color: Colors.orange);
      return;
    }
    setState(() {
      _revLpn = l;
      _revNumero = (p.first['numero'] as num?)?.toInt();
      _revSorteado = sorteado;
      _revConteo.clear();
      _revResultado = null;
      _txtRevLpn.clear();
      _txtRevCodigo.clear();
      _txtRevObs.clear();
    });
  }

  Future<void> _revSortear() async {
    final ot = _revOt;
    if (ot == null) return;
    try {
      final lpn = await supabase.rpc('wms_ot_revision_sortear', params: {'p_orden_id': ot['orden_id']});
      if (lpn == null || lpn.toString().isEmpty) {
        _notificar('Esta OT todavía no tiene pallets cerrados.', color: Colors.orange);
        return;
      }
      _revEmpezar(lpn.toString(), sorteado: true);
    } catch (e, st) {
      registrarErrorApp('REVISION_OT', e, st);
      _notificar('No se pudo sortear: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    }
  }

  /// Escaneó (o escribió) un producto: se busca y se pide cajas, lote y vencimiento.
  Future<void> _revAgregarProducto(String codigo, {int? editar}) async {
    final cod = codigo.trim().toUpperCase();
    if (cod.isEmpty && editar == null) return;
    Map<String, dynamic> prod;
    if (editar != null) {
      prod = Map<String, dynamic>.from(_revConteo[editar]);
    } else {
      try {
        final res = await rpcLectura('wms_ot_revision_producto', {'p_codigo': cod, 'p_bodega': bodegaActiva});
        if (res == null) {
          _notificar('No se encontró el producto $cod en la maestra.', color: Colors.orange);
          return;
        }
        prod = Map<String, dynamic>.from(res as Map);
      } catch (e, st) {
        registrarErrorApp('REVISION_OT', e, st);
        _notificar('No se pudo buscar el producto: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
        return;
      }
    }
    if (!mounted) return;
    final mult = ((prod['multiplo'] as num?)?.toInt() ?? 1).clamp(1, 100000);
    final txtCajas = TextEditingController(text: editar != null ? '${prod['cajas'] ?? ''}' : '');
    final txtSueltas = TextEditingController(text: editar != null && (prod['sueltas'] ?? 0) != 0 ? '${prod['sueltas']}' : '');
    final txtLote = TextEditingController(text: editar != null ? (prod['lote'] ?? '').toString() : '');
    final txtVenc = TextEditingController(text: editar != null ? (prod['vencimiento'] ?? '').toString() : '');
    String error = '';
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        void guardar() {
          final cj = int.tryParse(txtCajas.text.trim()) ?? 0;
          final su = int.tryParse(txtSueltas.text.trim()) ?? 0;
          final v = txtVenc.text.trim();
          if (cj <= 0 && su <= 0) {
            setD(() => error = 'Anote cuántas cajas (o unidades sueltas) contó.');
            return;
          }
          if (v.isNotEmpty && !RegExp(r'^\d{2}/\d{2}/\d{4}$').hasMatch(v)) {
            setD(() => error = 'Vencimiento: use DD/MM/AAAA, o déjelo vacío si la caja no trae fecha.');
            return;
          }
          Navigator.pop(ctx, true);
        }

        return AlertDialog(
          title: Text('${prod['sku']}', style: const TextStyle(fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((prod['descripcion'] ?? '').toString(), style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
              Text(mult > 1 ? 'Caja de $mult unidades' : 'Se cuenta por unidad',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F766E))),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: txtCajas,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: mult > 1 ? 'Cajas' : 'Unidades', border: const OutlineInputBorder()),
                  ),
                ),
                if (mult > 1) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: txtSueltas,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Sueltas', border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: txtLote,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [UpperCaseTextFormatter()],
                decoration: const InputDecoration(labelText: 'Lote', helperText: 'Como dice la caja · vacío si no trae', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: txtVenc,
                keyboardType: TextInputType.number,
                inputFormatters: [FechaInputFormatter()],
                decoration: const InputDecoration(labelText: 'Vencimiento', hintText: 'DD/MM/AAAA', helperText: 'Vacío si la caja no trae fecha', border: OutlineInputBorder()),
              ),
              if (error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(error, style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.bold, fontSize: 12)),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('CANCELAR')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
              onPressed: guardar,
              child: const Text('GUARDAR', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      }),
    );
    if (ok != true || !mounted) return;
    final cj = int.tryParse(txtCajas.text.trim()) ?? 0;
    final su = int.tryParse(txtSueltas.text.trim()) ?? 0;
    final linea = {
      'sku': prod['sku'],
      'descripcion': prod['descripcion'],
      'multiplo': mult,
      'cajas': cj,
      'sueltas': su,
      'unidades': mult > 1 ? cj * mult + su : cj,
      'lote': txtLote.text.trim(),
      'vencimiento': txtVenc.text.trim(),
    };
    setState(() {
      if (editar != null) {
        _revConteo[editar] = linea;
      } else {
        _revConteo.add(linea);
      }
      _txtRevCodigo.clear();
    });
  }

  Future<void> _revTerminar() async {
    final ot = _revOt, lpn = _revLpn;
    if (ot == null || lpn == null || _revGuardando) return;
    if (_revConteo.isEmpty) {
      _notificar('Anote al menos un producto del pallet.', color: Colors.orange);
      return;
    }
    final seguro = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Terminó de contar?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('Anotó ${_revConteo.length} línea(s) en $lpn. Lo que no anotó cuenta como que no estaba en el pallet.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('SEGUIR CONTANDO')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('TERMINAR Y COMPARAR')),
        ],
      ),
    );
    if (seguro != true) return;
    setState(() => _revGuardando = true);
    try {
      final res = await supabase.rpc('wms_ot_revision_guardar', params: {
        'p_orden_id': ot['orden_id'],
        'p_lpn': lpn,
        'p_conteo': _revConteo
            .map((l) => {'sku': l['sku'], 'lote': l['lote'], 'vencimiento': l['vencimiento'], 'unidades': l['unidades']})
            .toList(),
        'p_sorteado': _revSorteado,
        'p_observacion': _txtRevObs.text.trim(),
        'p_usuario': _usuarioRf(),
      });
      if (!mounted) return;
      setState(() => _revResultado = Map<String, dynamic>.from(res as Map));
    } catch (e, st) {
      registrarErrorApp('REVISION_OT', e, st);
      _notificar('No se pudo guardar la revisión: ${_mensajeError(e)}', color: const Color(0xFFB91C1C));
    } finally {
      if (mounted) setState(() => _revGuardando = false);
    }
  }

  /// Atrás dentro del módulo: resultado/revisión → pallets de la OT → lista de OT. false = ya está en la lista.
  bool _revVolver() {
    if (_revLpn != null) {
      if (_revResultado == null && _revConteo.isNotEmpty) {
        showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('¿Salir sin terminar?'),
            content: const Text('Lo anotado en este pallet se pierde.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('SEGUIR')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('SALIR')),
            ],
          ),
        ).then((salir) {
          if (salir == true && mounted) {
            setState(() {
              _revLpn = null;
              _revConteo.clear();
            });
          }
        });
        return true;
      }
      final ot = _revOt;
      setState(() {
        _revLpn = null;
        _revResultado = null;
        _revConteo.clear();
      });
      if (ot != null) _revAbrirOt(ot);
      return true;
    }
    if (_revOt != null) {
      setState(() => _revOt = null);
      _revCargarOts();
      return true;
    }
    return false;
  }

  // ------------------------------------------------------------------ vistas
  Widget _construirVistaRevisionOt() {
    if (_revLpn != null && _revResultado != null) return _revVistaResultado();
    if (_revLpn != null) return _revVistaConteo();
    if (_revOt != null) return _revVistaPallets();
    return RefreshIndicator(
      onRefresh: _revCargarOts,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 86),
        children: [
          _TarjetaMovil(
            borderColor: const Color(0xFF99F6E4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(
                  child: Text('REVISIÓN DE PALLETS OT',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF0F766E))),
                ),
                IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.sync, size: 20), onPressed: _revCargarOts),
              ]),
              const Text(
                  'Antes de enviar a Concepción: elija la OT, tome un pallet (al azar o el que quiera) y cuente lo que trae '
                  'sin mirar el sistema. El WMS compara cantidad, lote y vencimiento.',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF475569))),
            ]),
          ),
          const SizedBox(height: 10),
          if (_revCargando) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
          if (!_revCargando && _revOts.isEmpty)
            const _TarjetaMovil(child: Text('No hay OT con pallets cerrados para revisar.', style: TextStyle(color: Color(0xFF64748B)))),
          ..._revOts.map((ot) {
            final rev = (ot['pallets_revisados'] as num?)?.toInt() ?? 0;
            final cer = (ot['pallets_cerrados'] as num?)?.toInt() ?? 0;
            final dif = (ot['diferencias_pendientes'] as num?)?.toInt() ?? 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                onTap: () => _revAbrirOt(ot),
                child: _TarjetaMovil(
                  borderColor: dif > 0 ? const Color(0xFFFDBA74) : const Color(0xFFCBD5E1),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${ot['numero_ot']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                        Text('${ot['destino'] ?? ''}', style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569))),
                        const SizedBox(height: 4),
                        Text('Revisados $rev de $cer pallets cerrados',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold,
                                color: rev > 0 ? const Color(0xFF047857) : const Color(0xFF64748B))),
                        if (dif > 0)
                          Text('$dif con diferencias por corregir',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFC2410C))),
                      ]),
                    ),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _revChip(String texto, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withAlpha(31),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withAlpha(153)),
        ),
        child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color)),
      );

  Widget _revVistaPallets() {
    final ot = _revOt!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 86),
      children: [
        _TarjetaMovil(
          borderColor: const Color(0xFF99F6E4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: _revVolver),
              Expanded(
                child: Text('${ot['numero_ot']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              ),
            ]),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
                onPressed: _revPallets.isEmpty ? null : _revSortear,
                icon: const Icon(Icons.casino_rounded),
                label: const Text('SORTEAR UN PALLET', style: TextStyle(fontWeight: FontWeight.w900)),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _txtRevLpn,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [UpperCaseTextFormatter()],
              decoration: InputDecoration(
                labelText: 'O escanee el LPN que quiere revisar',
                prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.camera_alt_outlined),
                  onPressed: () async {
                    await _escanearParaCampo(_txtRevLpn, 'Escanear LPN del pallet');
                    if (_txtRevLpn.text.trim().isNotEmpty) _revEmpezar(_txtRevLpn.text, sorteado: false);
                  },
                ),
              ),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) _revEmpezar(v, sorteado: false);
              },
            ),
          ]),
        ),
        const SizedBox(height: 10),
        if (_revCargando) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
        if (!_revCargando && _revPallets.isEmpty)
          const _TarjetaMovil(child: Text('Esta OT no tiene pallets cerrados.', style: TextStyle(color: Color(0xFF64748B)))),
        ..._revPallets.map((p) {
          final r = p['revision'] is Map ? Map<String, dynamic>.from(p['revision'] as Map) : null;
          final chip = r == null
              ? _revChip('Sin revisar', const Color(0xFF64748B))
              : r['resultado'] == 'CONFORME'
                  ? _revChip('Conforme', const Color(0xFF047857))
                  : (r['resuelta'] == true
                      ? _revChip('Diferencia corregida', const Color(0xFF0369A1))
                      : _revChip('Con diferencias', const Color(0xFFC2410C)));
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              onTap: () => _revEmpezar((p['lpn'] ?? '').toString(), sorteado: false),
              child: _TarjetaMovil(
                child: Row(children: [
                  Text('Pallet ${p['numero']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${p['lpn']}', style: const TextStyle(fontSize: 12.5, color: Color(0xFF334155)))),
                  chip,
                ]),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _revVistaConteo() {
    final totalUn = _revConteo.fold<int>(0, (s, l) => s + ((l['unidades'] as num?)?.toInt() ?? 0));
    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          children: [
            _TarjetaMovil(
              borderColor: const Color(0xFF99F6E4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: _revVolver),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('$_revLpn', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      Text('${_revOt?['numero_ot']} · pallet ${_revNumero ?? ''}${_revSorteado ? ' · sorteado' : ''}',
                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569))),
                    ]),
                  ),
                ]),
                const Text(
                    'Baje el pallet y cuente todo. Por cada producto (y cada lote distinto): escanéelo y anote cajas, lote '
                    'y vencimiento tal como dice la caja.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF475569))),
                const SizedBox(height: 10),
                TextField(
                  controller: _txtRevCodigo,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseTextFormatter()],
                  decoration: InputDecoration(
                    labelText: 'Escanear producto o escribir SKU',
                    prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.camera_alt_outlined),
                      onPressed: () async {
                        await _escanearParaCampo(_txtRevCodigo, 'Escanear producto');
                        if (_txtRevCodigo.text.trim().isNotEmpty) await _revAgregarProducto(_txtRevCodigo.text);
                      },
                    ),
                  ),
                  onSubmitted: (v) => _revAgregarProducto(v),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            if (_revConteo.isEmpty)
              const _TarjetaMovil(child: Text('Todavía no anota productos.', style: TextStyle(color: Color(0xFF64748B)))),
            ..._revConteo.asMap().entries.map((e) {
              final l = e.value;
              final mult = (l['multiplo'] as num?)?.toInt() ?? 1;
              final cant = mult > 1
                  ? '${l['cajas']} cj × $mult${(l['sueltas'] ?? 0) != 0 ? ' + ${l['sueltas']}' : ''} = ${l['unidades']} UN'
                  : '${l['unidades']} UN';
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _TarjetaMovil(
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${l['sku']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                        Text(cant, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F766E))),
                        Text('Lote ${((l['lote'] ?? '') as String).isEmpty ? 'S/L' : l['lote']} · '
                            'Venc. ${((l['vencimiento'] ?? '') as String).isEmpty ? 'S/F' : l['vencimiento']}',
                            style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569))),
                      ]),
                    ),
                    IconButton(
                      tooltip: 'Corregir',
                      icon: const Icon(Icons.edit_outlined, color: Color(0xFF475569)),
                      onPressed: () => _revAgregarProducto('', editar: e.key),
                    ),
                    IconButton(
                      tooltip: 'Quitar',
                      icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                      onPressed: () => setState(() => _revConteo.removeAt(e.key)),
                    ),
                  ]),
                ),
              );
            }),
            const SizedBox(height: 6),
            TextField(
              controller: _txtRevObs,
              decoration: const InputDecoration(labelText: 'Observación (opcional)', border: OutlineInputBorder()),
            ),
          ],
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
              onPressed: _revGuardando || _revConteo.isEmpty ? null : _revTerminar,
              icon: _revGuardando
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.fact_check_rounded),
              label: Text(_revConteo.isEmpty ? 'TERMINAR REVISIÓN' : 'TERMINAR REVISIÓN · $totalUn UN',
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _revVistaResultado() {
    final r = _revResultado!;
    final ok = r['resultado'] == 'CONFORME';
    final lineas = List<Map<String, dynamic>>.from(((r['lineas'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)));
    String lv(dynamic lote, dynamic venc) => '${lote ?? 'S/L'} · ${venc ?? 'S/F'}';
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 86),
      children: [
        _TarjetaMovil(
          borderColor: ok ? const Color(0xFF6EE7B7) : const Color(0xFFFDBA74),
          child: Column(children: [
            Icon(ok ? Icons.verified_rounded : Icons.report_problem_rounded,
                size: 48, color: ok ? const Color(0xFF047857) : const Color(0xFFC2410C)),
            Text(ok ? 'PALLET CONFORME' : 'PALLET CON DIFERENCIAS',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18,
                    color: ok ? const Color(0xFF047857) : const Color(0xFFC2410C))),
            Text('${r['lpn']} · ${r['numero_ot']}', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
            Text('Sistema ${r['unidades_sistema'] ?? 0} UN · contado ${r['unidades_contadas'] ?? 0} UN',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
            if (!ok)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Avise al supervisor: se corrige en el PC (Cargas de camión → Cambiar lote / fecha).',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: Color(0xFF9A3412))),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        ...lineas.map((l) {
          final est = (l['estado'] ?? '').toString();
          final dif = ((l['unidades_contadas'] as num?)?.toInt() ?? 0) - ((l['unidades_sistema'] as num?)?.toInt() ?? 0);
          final (String txt, Color col) = switch (est) {
            'OK' => ('Coincide', const Color(0xFF047857)),
            'FALTAN' => ('Faltan ${-dif} UN', const Color(0xFFC2410C)),
            'SOBRAN' => ('Sobran $dif UN', const Color(0xFFC2410C)),
            'LOTE_FECHA_DISTINTA' => ('Lote o fecha distinta', const Color(0xFFC2410C)),
            'NO_ENCONTRADO' => ('No se encontró en el pallet', const Color(0xFFB91C1C)),
            'NO_ESTABA' => ('No debía estar en el pallet', const Color(0xFFB91C1C)),
            _ => (est, const Color(0xFF64748B)),
          };
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _TarjetaMovil(
              borderColor: est == 'OK' ? const Color(0xFFCBD5E1) : col.withAlpha(128),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${l['sku']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13))),
                  _revChip(txt, col),
                ]),
                if ((l['descripcion'] ?? '').toString().isNotEmpty)
                  Text('${l['descripcion']}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                if (l['lote_sistema'] != null || l['venc_sistema'] != null)
                  Text('Sistema: ${l['unidades_sistema']} UN · ${lv(l['lote_sistema'], l['venc_sistema'])}',
                      style: const TextStyle(fontSize: 11.5)),
                if (l['lote_contado'] != null || l['venc_contado'] != null)
                  Text('Contado: ${l['unidades_contadas']} UN · ${lv(l['lote_contado'], l['venc_contado'])}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
              ]),
            ),
          );
        }),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
            onPressed: _revVolver,
            icon: const Icon(Icons.playlist_add_check_rounded),
            label: const Text('REVISAR OTRO PALLET', style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
      ],
    );
  }
}
