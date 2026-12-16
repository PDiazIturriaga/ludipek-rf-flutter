// Descarga de camión, en Recepción antes de elegir la OC (script 119).
//   · INICIAR: contenedor y/o patente, tipo de carga y, si hay, OC/PO, guía y nota. Parte el conteo.
//   · TERMINAR: queda "descargado, listo para recepcionar". Después de las 17:30 pide el motivo.
//   · Si pasa más de 1 hora descargado sin recepción, pide el motivo de la espera.
//   · "Usar en la recepción" deja el contenedor escrito para el paso 1.
// La recepción del contenedor se detecta sola al escanear su primer pallet. No toca el resto de Recepción.
part of '../main.dart';

class _DescargaCamion extends StatefulWidget {
  final void Function(String texto, {Color color}) notificar;
  final String Function(Object e) mensajeError;
  final void Function(String contenedor) usarContenedor;
  const _DescargaCamion({required this.notificar, required this.mensajeError, required this.usarContenedor});
  @override
  State<_DescargaCamion> createState() => _DescargaCamionState();
}

class _DescargaCamionState extends State<_DescargaCamion> {
  bool _cargando = true;
  bool _abierta = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  Timer? _reloj;
  DateTime _leidoEn = DateTime.now();

  @override
  void initState() {
    super.initState();
    _cargar();
    // El tiempo corre en pantalla cada 30 s; la lista se vuelve a leer cada 2 min
    _reloj = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      if (DateTime.now().difference(_leidoEn).inMinutes >= 2) {
        _cargar(silencioso: true);
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  String _t(dynamic v) => (v ?? '').toString().trim();
  String _usuario() => (usuarioActivo?['usuario'] ?? 'APP_RF').toString();

  DateTime? _fecha(dynamic v) {
    final s = _t(v);
    if (s.isEmpty) return null;
    return DateTime.tryParse(s)?.toLocal();
  }

  String _duracion(Duration d) {
    final m = d.inMinutes < 0 ? 0 : d.inMinutes;
    if (m < 60) return '$m min';
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0 ? '$h h' : '$h h $r min';
  }

  String _hora(DateTime? f) => f == null ? '' : DateFormat('HH:mm').format(f);

  String _nombre(Map<String, dynamic> d) {
    final c = _t(d['contenedor']);
    final p = _t(d['patente']);
    if (c.isNotEmpty && p.isNotEmpty) return '$c · $p';
    return c.isNotEmpty ? c : 'Camión $p';
  }

  /// Hora de fin del horario normal (17:30 por defecto, viene del servidor)
  bool _fueraDeHorario(Map<String, dynamic> d) {
    final partes = (_t(d['hora_fin_horario']).isEmpty ? '17:30' : _t(d['hora_fin_horario'])).split(':');
    final h = int.tryParse(partes.first) ?? 17;
    final m = partes.length > 1 ? (int.tryParse(partes[1]) ?? 30) : 30;
    final ahora = DateTime.now();
    return ahora.hour > h || (ahora.hour == h && ahora.minute > m);
  }

  Future<void> _cargar({bool silencioso = false}) async {
    if (!silencioso) {
      setState(() {
        _cargando = true;
        _error = null;
      });
    }
    try {
      final dynamic res = await supabase.rpc('wms_descargas_activas', params: {'p_bodega': bodegaActiva});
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
          _error = null;
          _leidoEn = DateTime.now();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = widget.mensajeError(e);
          _leidoEn = DateTime.now();
        });
      }
    }
  }

  Future<bool> _rpc(String funcion, Map<String, dynamic> params, String ok) async {
    try {
      await supabase.rpc(funcion, params: params);
      widget.notificar(ok, color: const Color(0xFF047857));
      await _cargar(silencioso: true);
      return true;
    } catch (e) {
      widget.notificar(widget.mensajeError(e), color: const Color(0xFFDC2626));
      return false;
    }
  }

  Future<String?> _escanear(String titulo) async {
    final cod = await showDialog<String>(context: context, builder: (_) => _DialogoEscanerVivo(titulo: titulo));
    if (cod == null || cod.trim().isEmpty) return null;
    return cod.trim().toUpperCase();
  }

  Widget _campo(TextEditingController c, String etiqueta, {IconData? icono, bool escanear = false, String? ayuda}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: c,
        textCapitalization: TextCapitalization.characters,
        inputFormatters: [UpperCaseTextFormatter()],
        decoration: InputDecoration(
          labelText: etiqueta,
          helperText: ayuda,
          prefixIcon: icono == null ? null : Icon(icono),
          suffixIcon: escanear
              ? IconButton(
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: () async {
                    final v = await _escanear('Escanear $etiqueta');
                    if (v != null) c.text = v;
                  })
              : null,
        ),
      ),
    );
  }

  Future<void> _iniciar() async {
    final txtCont = TextEditingController();
    final txtPatente = TextEditingController();
    final txtOc = TextEditingController();
    final txtGuia = TextEditingController();
    final txtNota = TextEditingController();
    String tipo = 'PALETIZADO';
    String? error;
    bool guardando = false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Future<void> guardar() async {
          if (txtCont.text.trim().isEmpty && txtPatente.text.trim().isEmpty) {
            setD(() => error = 'Escriba el N° de contenedor o la patente del camión.');
            return;
          }
          setD(() {
            guardando = true;
            error = null;
          });
          final listo = await _rpc('wms_descarga_iniciar', {
            'p_bodega': bodegaActiva,
            'p_contenedor': txtCont.text.trim(),
            'p_patente': txtPatente.text.trim(),
            'p_tipo_carga': tipo,
            'p_numero_oc': txtOc.text.trim(),
            'p_guia': txtGuia.text.trim(),
            'p_nota': txtNota.text.trim(),
            'p_usuario': _usuario(),
          }, 'Descarga iniciada: el tiempo está corriendo.');
          if (!ctx.mounted) return;
          if (listo) {
            Navigator.pop(ctx, true);
          } else {
            setD(() => guardando = false);
          }
        }

        return AlertDialog(
          title: const Text('Iniciar descarga', style: TextStyle(fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _campo(txtCont, 'N° de contenedor', icono: Icons.inventory_2_outlined, escanear: true, ayuda: 'Ej: MSMU6128295'),
            _campo(txtPatente, 'Patente del camión', icono: Icons.local_shipping_outlined),
            const Text('Tipo de carga', style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
            const SizedBox(height: 4),
            Wrap(spacing: 6, children: [
              ChoiceChip(label: const Text('Paletizado'), selected: tipo == 'PALETIZADO', onSelected: (_) => setD(() => tipo = 'PALETIZADO')),
              ChoiceChip(label: const Text('A granel (cajas sueltas)'), selected: tipo == 'A_GRANEL', onSelected: (_) => setD(() => tipo = 'A_GRANEL')),
            ]),
            const SizedBox(height: 10),
            const Text('Si los tiene (opcional):', style: TextStyle(fontSize: 12, color: Color(0xFF475569))),
            const SizedBox(height: 4),
            _campo(txtOc, 'OC / PO', icono: Icons.receipt_long_outlined),
            _campo(txtGuia, 'N° de guía', icono: Icons.description_outlined, escanear: true),
            _campo(txtNota, 'Nota', icono: Icons.notes_outlined),
            if (error != null)
              Text(error!, style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.bold, fontSize: 12.5)),
          ])),
          actions: [
            TextButton(onPressed: guardando ? null : () => Navigator.pop(ctx, false), child: const Text('CANCELAR')),
            ElevatedButton.icon(
              onPressed: guardando ? null : guardar,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('INICIAR'),
            ),
          ],
        );
      }),
    );
    for (final c in [txtCont, txtPatente, txtOc, txtGuia, txtNota]) {
      c.dispose();
    }
    if (ok == true && mounted) setState(() => _abierta = true);
  }

  Future<void> _terminar(Map<String, dynamic> d) async {
    final txtPallets = TextEditingController();
    final txtMotivo = TextEditingController();
    final fuera = _fueraDeHorario(d);
    String? error;
    bool guardando = false;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Future<void> guardar() async {
          if (fuera && txtMotivo.text.trim().isEmpty) {
            setD(() => error = 'Termina fuera de horario: escriba el motivo.');
            return;
          }
          setD(() {
            guardando = true;
            error = null;
          });
          final listo = await _rpc('wms_descarga_terminar', {
            'p_id': d['id'],
            'p_pallets': int.tryParse(txtPallets.text.trim()),
            'p_motivo_fuera_horario': txtMotivo.text.trim(),
            'p_usuario': _usuario(),
          }, '${_nombre(d)} descargado: listo para recepcionar.');
          if (!ctx.mounted) return;
          if (listo) {
            Navigator.pop(ctx, true);
          } else {
            setD(() => guardando = false);
          }
        }

        final inicio = _fecha(d['inicio_en']);
        return AlertDialog(
          title: Text('Terminar descarga · ${_nombre(d)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Empezó a las ${_hora(inicio)} · lleva ${inicio == null ? '—' : _duracion(DateTime.now().difference(inicio))}',
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
            const SizedBox(height: 10),
            TextField(
              controller: txtPallets,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _t(d['tipo_carga']) == 'A_GRANEL' ? 'Bultos descargados (opcional)' : 'Pallets descargados (opcional)',
                prefixIcon: const Icon(Icons.pallet),
              ),
            ),
            if (fuera) ...[
              const SizedBox(height: 10),
              Text('Son más de las ${_t(d['hora_fin_horario']).isEmpty ? '17:30' : _t(d['hora_fin_horario'])}: la descarga termina fuera de horario.',
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFFB45309), fontWeight: FontWeight.w600)),
              TextField(
                controller: txtMotivo,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Motivo (obligatorio)', prefixIcon: Icon(Icons.edit_note)),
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
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
              onPressed: guardando ? null : guardar,
              icon: const Icon(Icons.check_rounded),
              label: const Text('TERMINAR'),
            ),
          ],
        );
      }),
    );
    txtPallets.dispose();
    txtMotivo.dispose();
  }

  Future<void> _pedirTexto(Map<String, dynamic> d, {required String titulo, required String etiqueta,
      required String funcion, required String ok}) async {
    final txt = TextEditingController();
    final motivo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        content: TextField(controller: txt, maxLines: 3, autofocus: true, decoration: InputDecoration(labelText: etiqueta)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCELAR')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, txt.text.trim()), child: const Text('GUARDAR')),
        ],
      ),
    );
    txt.dispose();
    if (motivo == null) return;
    if (motivo.isEmpty) {
      widget.notificar('Escriba el motivo.', color: const Color(0xFFD97706));
      return;
    }
    await _rpc(funcion, {'p_id': d['id'], 'p_motivo': motivo, 'p_usuario': _usuario()}, ok);
  }

  Widget _fila(Map<String, dynamic> d) {
    final estado = _t(d['estado_calc']);
    final inicio = _fecha(d['inicio_en']);
    final fin = _fecha(d['fin_en']);
    final ahora = DateTime.now();
    final paletizado = _t(d['tipo_carga']) != 'A_GRANEL';
    final limiteDesc = int.tryParse(_t(d['limite_descarga'])) ?? 60;
    final limiteEsp = int.tryParse(_t(d['limite_espera'])) ?? 60;

    Color color;
    String titulo;
    String detalle;
    final acciones = <Widget>[];
    if (estado == 'EN_DESCARGA') {
      final dur = inicio == null ? Duration.zero : ahora.difference(inicio);
      final excede = paletizado && dur.inMinutes > limiteDesc;
      color = excede ? const Color(0xFFDC2626) : const Color(0xFFD97706);
      titulo = 'EN DESCARGA · ${_duracion(dur)}';
      detalle = 'Desde las ${_hora(inicio)}${paletizado ? ' · paletizado (máx. $limiteDesc min)' : ' · a granel'}'
          '${excede ? ' · SUPERÓ EL TIEMPO' : ''}';
      acciones.add(ElevatedButton.icon(
        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF047857), foregroundColor: Colors.white),
        onPressed: () => _terminar(d),
        icon: const Icon(Icons.stop_rounded, size: 18),
        label: const Text('TERMINAR'),
      ));
    } else if (estado == 'DESCARGADO') {
      final espera = fin == null ? Duration.zero : ahora.difference(fin);
      final atrasado = espera.inMinutes > limiteEsp;
      final conMotivo = _t(d['motivo_espera']).isNotEmpty;
      color = atrasado && !conMotivo ? const Color(0xFFDC2626) : const Color(0xFF1D4ED8);
      titulo = 'LISTO PARA RECEPCIONAR · hace ${_duracion(espera)}';
      final durDesc = (inicio != null && fin != null) ? _duracion(fin.difference(inicio)) : '—';
      final nPallets = _t(d['pallets']);
      final unidadCarga = paletizado ? 'pallets' : 'bultos';
      final motivoEspera = _t(d['motivo_espera']);
      var textoEspera = '';
      if (conMotivo) {
        textoEspera = ' · motivo espera: $motivoEspera';
      } else if (atrasado) {
        textoEspera = ' · MÁS DE $limiteEsp MIN ESPERANDO';
      }
      final textoPallets = nPallets.isEmpty ? '' : ' · $nPallets $unidadCarga';
      detalle = 'Descarga ${_hora(inicio)}–${_hora(fin)} ($durDesc)$textoPallets$textoEspera';
      final cont = _t(d['contenedor']).isNotEmpty ? _t(d['contenedor']) : _t(d['patente']);
      acciones.add(ElevatedButton.icon(
        onPressed: () {
          widget.usarContenedor(cont);
          widget.notificar('Contenedor $cont listo en el paso 1: elija la OC.', color: const Color(0xFF1D4ED8));
        },
        icon: const Icon(Icons.move_to_inbox_rounded, size: 18),
        label: const Text('RECEPCIONAR'),
      ));
      if (atrasado && !conMotivo) {
        acciones.add(OutlinedButton(
          onPressed: () => _pedirTexto(d, titulo: 'Motivo de la espera', etiqueta: '¿Por qué no se ha recepcionado?',
              funcion: 'wms_descarga_motivo_espera', ok: 'Motivo guardado.'),
          child: const Text('MOTIVO'),
        ));
      }
    } else {
      color = const Color(0xFF047857);
      final rec = _fecha(d['recepcion_inicio']);
      titulo = 'EN RECEPCIÓN desde las ${_hora(rec)}';
      final esp = int.tryParse(_t(d['minutos_espera']));
      final textoEsp = esp == null ? '' : ' · esperó ${_duracion(Duration(minutes: esp))}';
      detalle = '${_t(d['pallets_recibidos'])} pallet(s) recibidos$textoEsp';
    }
    final extra = [
      if (_t(d['numero_oc']).isNotEmpty) 'OC ${_t(d['numero_oc'])}',
      if (_t(d['guia']).isNotEmpty) 'Guía ${_t(d['guia'])}',
      if (_t(d['nota']).isNotEmpty) _t(d['nota']),
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(120)),
        color: color.withAlpha(14),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(_nombre(d), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5))),
          if (estado != 'EN_RECEPCION')
            PopupMenuButton<String>(
              tooltip: 'Más',
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (_) => _pedirTexto(d, titulo: 'Anular descarga', etiqueta: '¿Por qué se anula?',
                  funcion: 'wms_descarga_anular', ok: 'Descarga anulada.'),
              itemBuilder: (_) => const [PopupMenuItem(value: 'ANULAR', child: Text('Anular (registro equivocado)'))],
            ),
        ]),
        Text(titulo, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: color)),
        Text(detalle, style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569))),
        if (extra.isNotEmpty) Text(extra, style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569))),
        if (acciones.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: acciones),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enCurso = _items.where((d) => _t(d['estado_calc']) == 'EN_DESCARGA').length;
    final listos = _items.where((d) => _t(d['estado_calc']) == 'DESCARGADO').length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _TarjetaMovil(
        borderColor: const Color(0xFF93C5FD),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(
            onTap: () => setState(() => _abierta = !_abierta),
            child: Row(children: [
              const Icon(Icons.local_shipping_rounded, color: Color(0xFF1D4ED8)),
              const SizedBox(width: 6),
              Expanded(child: Text(
                'DESCARGA DE CAMIÓN${(enCurso + listos) > 0 ? '  ·  $enCurso en curso · $listos por recepcionar' : ''}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              )),
              IconButton(tooltip: 'Actualizar', icon: const Icon(Icons.refresh, size: 20), onPressed: _cargando ? null : () => _cargar()),
              Icon(_abierta ? Icons.expand_less : Icons.expand_more),
            ]),
          ),
          if (_abierta) ...[
            const Text('Al llegar el camión, inicie la descarga: el WMS mide cuánto demora y cuánto espera para recepcionar.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
            const SizedBox(height: 8),
            if (_cargando)
              const LinearProgressIndicator()
            else if (_error != null)
              Text('No se pudieron leer las descargas: $_error', style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)))
            else
              ..._items.map(_fila),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8), foregroundColor: Colors.white),
                onPressed: _iniciar,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('INICIAR DESCARGA'),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
