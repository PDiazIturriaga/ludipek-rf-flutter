// ignore_for_file: invalid_use_of_protected_member
// Núcleo: mis tareas de conteo, borradores, permisos RF, mesas de packing y avisos.
// Parte de main.dart: métodos de la pantalla principal (_TerminalRfScreenState) movidos tal cual.
// Los datos (campos) de este módulo siguen declarados en main.dart.
part of '../main.dart';

extension _RfBase on _TerminalRfScreenState {
  Future<void> _cargarMisTareasConteo() async {
    _tareasConteoLeidas = DateTime.now();
    final minima = await versionMinimaServidor();
    if (mounted && versionDesactualizada(minima) != _hayVersionNueva) {
      setState(() => _hayVersionNueva = versionDesactualizada(minima));
    }
    try {
      final res = await rpcLectura('wms_tareas_conteo', {
        'p_bodega': bodegaActiva,
        'p_usuario': _usuarioRf(),
        'p_solo_abiertas': true,
      });
      final lista = List<Map<String, dynamic>>.from((res as List).map((e) => Map<String, dynamic>.from(e as Map)))
          .where((t) => t['estado'] == 'PENDIENTE' || t['estado'] == 'EN_PROCESO')
          .toList();
      // Tareas con todo contado se cierran solas
      final completas = lista.where((t) {
        final total = (t['total'] as num?)?.toInt() ?? 0;
        final avance = (t['avance'] as num?)?.toInt() ?? 0;
        return total > 0 && avance >= total;
      }).toList();
      for (final t in completas) {
        try {
          await supabase.rpc('wms_actualizar_tarea_conteo', params: {'p_id': t['id'], 'p_estado': 'COMPLETADA', 'p_usuario': _usuarioRf()});
          lista.remove(t);
          _notificar('¡${_tituloTareaConteo(t)} completada! (${t['avance']} de ${t['total']})', color: const Color(0xFF047857));
        } catch (_) {}
      }
      if (mounted) setState(() => _misTareasConteo = lista);
    } catch (_) {
      // Sin el script 09 en la base no hay tareas: el menú funciona igual
    }
  }

  // ===================================================================
  // AVISOS DE TAREAS ASIGNADAS (script 166): inventario general, cíclico (pasillo o SKU) y vacías.
  // Cada 45 s se pregunta al servidor; lo nuevo aparece arriba en cualquier pantalla y el teléfono vibra.
  // Tocar el aviso abre el módulo de la tarea. En el menú, los módulos con tareas quedan primero.
  // ===================================================================
  String get _claveAvisosVistos => 'avisos_vistos|${_usuarioRf().toUpperCase()}|$bodegaActiva';

  Future<void> _revisarAvisos() async {
    if (!mounted || usuarioActivo == null || _revisandoAvisos) return;
    _revisandoAvisos = true;
    try {
      if (!_avisosVistosLeidos) {
        _avisosVistosLeidos = true;
        try {
          final prefs = await SharedPreferences.getInstance();
          _avisosVistos.addAll(prefs.getStringList(_claveAvisosVistos) ?? const []);
        } catch (_) {}
      }
      final res = await rpcLectura('wms_mis_avisos', {'p_bodega': bodegaActiva, 'p_usuario': _usuarioRf()});
      if (!mounted || res == null) return;
      final m = Map<String, dynamic>.from(res as Map);
      final conteo = List<Map<String, dynamic>>.from(((m['conteo'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)));
      final inv = m['invgen'] == null ? null : Map<String, dynamic>.from(m['invgen'] as Map);
      final nuevos = <Map<String, dynamic>>[];
      // Al entrar (primera revisión de la sesión) se avisan TODAS las tareas pendientes, aunque ya se hayan visto antes
      final todas = _avisosPrimeraRevision;
      _avisosPrimeraRevision = false;
      for (final t in conteo) {
        if (todas || !_avisosVistos.contains('C${t['id']}')) nuevos.add({...t, '_clave': 'C${t['id']}'});
      }
      if (inv != null) {
        // un aviso por inventario y cada vez que le asignan más ubicaciones (o un reconteo)
        final clave = 'I${inv['evento_id']}-${inv['ultima_tarea']}-${inv['reconteos']}-${inv['equipo']}';
        if (todas || !_avisosVistos.contains(clave)) nuevos.add({...inv, 'tipo': 'INVGEN', '_clave': clave});
      }
      _avisosDiagnostico = '${DateFormat('HH:mm:ss').format(DateTime.now())} · ${conteo.length} tarea(s) de conteo · '
          '${inv == null ? 'sin inventario' : 'inventario ${inv['codigo']}'} · ${nuevos.length} por avisar';
      setState(() => _avisos = m);
      // Centro de notificaciones (script 170): el SERVIDOR dice qué es nuevo (cada asignación queda registrada).
      // Sin el script sigue la detección anterior. Al entrar, si no hay notificaciones sin leer, queda el resumen de tareas.
      final notifs = await _leerNotificaciones();
      if (notifs != null) {
        if (notifs.isNotEmpty) {
          nuevos
            ..clear()
            ..addAll(notifs);
        } else if (!todas) {
          nuevos.clear();
        }
        _avisosDiagnostico += ' · campana $_notifNoLeidas sin leer';
      }
      // Lo que ya está a la vista no se repite; queda "visto" recién cuando el operador lo atiende
      nuevos.removeWhere((x) => _avisosMostrados.contains(x['_clave']));
      if (nuevos.isEmpty || !mounted) return;
      _avisosMostrados.addAll(nuevos.map((x) => x['_clave'].toString()));
      final previo = _avisoNuevo;
      final claves = <String>[
        ...((previo?['_claves'] as List?) ?? const []).map((e) => e.toString()),
        ...nuevos.map((x) => x['_clave'].toString()),
      ];
      final idsNotif = <int>[
        ...((previo?['_notifs'] as List?) ?? const []).map((e) => (e as num).toInt()),
        ...nuevos.where((x) => x['_notif'] != null).map((x) => (x['_notif'] as num).toInt()),
      ];
      final aviso = (previo == null && nuevos.length == 1)
          ? nuevos.first
          : <String, dynamic>{'tipo': 'VARIAS', 'cantidad': claves.length, '_clave': 'V${DateTime.now().millisecondsSinceEpoch}'};
      aviso['_claves'] = claves;
      aviso['_notifs'] = idsNotif;
      aviso['_hora'] = DateTime.now();
      HapticFeedback.vibrate();
      camara.avisoTarea();   // Chrome: vibración y un "bip" para que se note aunque esté en otra pantalla
      setState(() => _avisoNuevo = aviso);
      _programarOcultarAviso(aviso);
      // si está en el menú, la tarjeta de tareas de conteo se actualiza de inmediato
      if (conteo.isNotEmpty) _refrescarTareasConteo();
    } catch (e, st) {
      _avisosDiagnostico = '${DateFormat('HH:mm:ss').format(DateTime.now())} · error: ${e.toString().split('\n').first}';
      // Sin el script 166 no hay avisos: la app funciona igual. El primer error queda registrado para revisarlo.
      if (!_avisosErrorRegistrado) {
        _avisosErrorRegistrado = true;
        registrarErrorApp('AVISOS', e, st);
      }
    } finally {
      _revisandoAvisos = false;
    }
  }

  /// Si en el PC se subió la versión mínima, el teléfono pide actualizar sin esperar al próximo inicio de sesión
  /// (antes un celular con la app abierta seguía días con la versión vieja).
  Future<void> _revisarVersionNueva() async {
    if (!mounted || _avisoVersionAbierto) return;
    final minima = await versionMinimaServidor();
    if (!mounted || _avisoVersionAbierto || !versionDesactualizada(minima)) return;
    _avisoVersionAbierto = true;
    try {
      await _guardarBorradores();   // lo que estaba haciendo queda guardado en el teléfono
    } catch (_) {}
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Row(children: [
            Icon(Icons.system_update_rounded, color: Color(0xFF1D4ED8)),
            SizedBox(width: 8),
            Expanded(child: Text('Hay una versión nueva', style: TextStyle(fontWeight: FontWeight.bold))),
          ]),
          content: Text('Se publicó la versión $minima y este teléfono tiene la $kVersionApp.\n\n'
              'Lo que estaba haciendo quedó guardado en el teléfono. Después de actualizar, vuelva a entrar con su usuario.'),
          actions: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8), foregroundColor: Colors.white),
              onPressed: () => camara.recargarApp(),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('ACTUALIZAR AHORA', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    _avisoVersionAbierto = false;
  }

  /// Notificaciones nuevas del servidor convertidas en avisos. null = el servidor no tiene el script 170.
  Future<List<Map<String, dynamic>>?> _leerNotificaciones() async {
    if (_notifServidor == false) return null;
    try {
      final r = await rpcLectura('wms_mis_notificaciones',
          {'p_bodega': bodegaActiva, 'p_usuario': _usuarioRf(), 'p_desde': _notifVersion});
      final m = Map<String, dynamic>.from(r as Map);
      final primeraVez = _notifServidor != true;   // aparece la campana
      _notifServidor = true;
      _notifVersion = (m['version'] as num?)?.toInt() ?? _notifVersion;
      final antes = _notifNoLeidas;
      _notifNoLeidas = (m['no_leidas'] as num?)?.toInt() ?? 0;
      if ((primeraVez || antes != _notifNoLeidas) && mounted) setState(() {});
      return ((m['nuevas'] as List?) ?? const []).map((e) => _avisoDesdeNotificacion(Map<String, dynamic>.from(e as Map))).toList();
    } catch (e) {
      final t = e.toString();
      if (t.contains('wms_mis_notificaciones') && (t.contains('Could not find') || t.contains('does not exist') || t.contains('PGRST202'))) {
        _notifServidor = false;   // sin script 170: la app sigue con la detección anterior
        return null;
      }
      rethrow;
    }
  }

  Map<String, dynamic> _avisoDesdeNotificacion(Map<String, dynamic> n) {
    final datos = n['datos'] is Map ? Map<String, dynamic>.from(n['datos'] as Map) : <String, dynamic>{};
    final tipoN = (n['tipo'] ?? '').toString();
    return {
      ...datos,
      'tipo': tipoN == 'CONTEO' ? (datos['tipo'] ?? 'PASILLO') : (tipoN == 'RECONTEO' ? 'RECONTEO' : 'INVGEN'),
      '_titulo': n['titulo'],
      '_detalle': n['detalle'],
      '_notif': n['id'],
      '_clave': 'N${n['id']}-${n['actualizada_en']}',   // si se le suman reconteos o pasillos, vuelve a avisar
    };
  }

  /// Notificaciones atendidas: quedan leídas en el servidor (sale de la campana con su hora de lectura)
  void _marcarNotificacionesLeidas(List<int>? ids) {
    if (_notifServidor != true || (ids != null && ids.isEmpty)) return;
    () async {
      try {
        await supabase.rpc('wms_marcar_notificaciones', params: {'p_ids': ids, 'p_usuario': _usuarioRf()});
        final r = await rpcLectura('wms_mis_notificaciones',
            {'p_bodega': bodegaActiva, 'p_usuario': _usuarioRf(), 'p_desde': _notifVersion});
        _notifNoLeidas = ((r as Map)['no_leidas'] as num?)?.toInt() ?? _notifNoLeidas;
        if (mounted) setState(() {});
      } catch (_) {}
    }();
  }

  /// Campana de la barra superior: contador de no leídas
  Widget _botonCampana() {
    return IconButton(
      tooltip: 'Notificaciones',
      onPressed: _abrirCentroNotificaciones,
      icon: Stack(clipBehavior: Clip.none, children: [
        const Icon(Icons.notifications_rounded, color: Colors.white),
        if (_notifNoLeidas > 0)
          Positioned(
            right: -6,
            top: -5,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              constraints: const BoxConstraints(minWidth: 18),
              decoration: BoxDecoration(color: const Color(0xFFDC2626), borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF0F172A), width: 1.5)),
              child: Text(_notifNoLeidas > 99 ? '99+' : '$_notifNoLeidas', textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
            ),
          ),
      ]),
    );
  }

  /// Centro de notificaciones: últimos 7 días, leídas y sin leer. Tocar una abre su módulo.
  Future<void> _abrirCentroNotificaciones() async {
    List<Map<String, dynamic>> lista = [];
    String? error;
    try {
      final r = await rpcLectura('wms_notificaciones_lista', {'p_bodega': bodegaActiva, 'p_usuario': _usuarioRf()});
      lista = ((r as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      error = 'No se pudieron leer las notificaciones: ${_mensajeError(e)}';
    }
    if (!mounted) return;
    String hora(dynamic v) {
      final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
      if (d == null) return '';
      final hoy = DateTime.now();
      final hh = DateFormat('HH:mm').format(d);
      return (d.year == hoy.year && d.month == hoy.month && d.day == hoy.day) ? hh : '${DateFormat('dd-MM').format(d)} $hh';
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.7,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
              child: Row(children: [
                const Expanded(child: Text('Notificaciones', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                if (lista.any((n) => n['leida'] != true))
                  TextButton.icon(
                    onPressed: () {
                      _marcarNotificacionesLeidas(null);
                      Navigator.of(ctx).pop();
                    },
                    icon: const Icon(Icons.done_all_rounded, size: 18),
                    label: const Text('Marcar todas leídas'),
                  ),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(error, textAlign: TextAlign.center)))
                  : lista.isEmpty
                      ? const Center(child: Text('Sin notificaciones en los últimos 7 días.', style: TextStyle(color: Color(0xFF64748B))))
                      : ListView.separated(
                          itemCount: lista.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, indent: 64),
                          itemBuilder: (_, i) {
                            final n = lista[i];
                            final aviso = _avisoDesdeNotificacion(n);
                            final e = _estiloAviso(aviso);
                            final leida = n['leida'] == true;
                            return ListTile(
                              tileColor: leida ? null : const Color(0xFFEEF2FF),
                              leading: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(color: e.color.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                                child: Icon(e.icono, color: e.color, size: 22),
                              ),
                              title: Text(e.titulo,
                                  style: TextStyle(fontWeight: leida ? FontWeight.w500 : FontWeight.w800, fontSize: 14)),
                              subtitle: Text(e.detalle, maxLines: 2, overflow: TextOverflow.ellipsis),
                              trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Text(hora(n['actualizada_en']), style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                if (!leida)
                                  Container(margin: const EdgeInsets.only(top: 6), width: 9, height: 9,
                                      decoration: const BoxDecoration(color: Color(0xFF4338CA), shape: BoxShape.circle)),
                              ]),
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _abrirAviso({...aviso, '_notifs': [n['id']]});
                              },
                            );
                          },
                        ),
            ),
          ]),
        ),
      ),
    );
  }

  /// Tareas pendientes por módulo (para ordenar el menú y mostrar el contador)
  int _tareasPendientesModulo(int idx) {
    final conteo = (_avisos['conteo'] as List?) ?? const [];
    int porTipo(String t) => conteo.where((x) => (x as Map)['tipo'] == t).length;
    switch (idx) {
      case 16:
        final inv = _avisos['invgen'] as Map?;
        if (inv == null) return 0;
        return ((inv['pendientes'] as num?) ?? 0).toInt() + ((inv['reconteos'] as num?) ?? 0).toInt() + ((inv['equipo'] as num?) ?? 0).toInt();
      case 3:
        return porTipo('PASILLO');
      case 7:
        return porTipo('SKU');
      case 6:
        return porTipo('VACIAS');
      default:
        return 0;
    }
  }

  Future<void> _abrirAviso(Map a) async {
    _timerOcultarAviso?.cancel();
    _marcarAvisoVisto(a);
    setState(() => _avisoNuevo = null);
    final tipo = (a['tipo'] ?? '').toString();
    if (tipo == 'PRUEBA') return;
    if (tipo == 'INVGEN' || tipo == 'RECONTEO') {
      _abrirModulo(16);
    } else if (tipo == 'VARIAS') {
      setState(() => _mostrarMenuCentral = true);   // en el menú quedan arriba los módulos con tareas
      _refrescarTareasConteo();
    } else {
      await _abrirTareaConteo(a);
    }
  }

  /// Icono, color, título y detalle de cada tipo de aviso
  ({IconData icono, Color color, String titulo, String detalle}) _estiloAviso(Map a) {
    final e = _estiloAvisoBase(a);
    // Las notificaciones del servidor traen su propio título y detalle
    final t = (a['_titulo'] ?? '').toString();
    final d = (a['_detalle'] ?? '').toString();
    return (icono: e.icono, color: e.color, titulo: t.isNotEmpty ? t : e.titulo, detalle: d.isNotEmpty ? d : e.detalle);
  }

  ({IconData icono, Color color, String titulo, String detalle}) _estiloAvisoBase(Map a) {
    switch ((a['tipo'] ?? '').toString()) {
      case 'RECONTEO':
        return (icono: Icons.replay_rounded, color: const Color(0xFFB45309), titulo: 'Reconteos asignados', detalle: 'Inventario general');
      case 'INVGEN':
        final p = ((a['pendientes'] as num?) ?? 0).toInt();
        final r = ((a['reconteos'] as num?) ?? 0).toInt();
        final e = ((a['equipo'] as num?) ?? 0).toInt();
        return (
          icono: Icons.inventory_2_rounded,
          color: const Color(0xFF4338CA),
          titulo: 'Inventario general ${a['codigo'] ?? ''}'.trim(),
          detalle: [
            if (p > 0) '$p ubicación(es) por contar',
            if (r > 0) '$r reconteo(s)',
            if (e > 0) '$e de su equipo',
          ].join(' · '),
        );
      case 'PRUEBA':
        return (
          icono: Icons.notifications_active_rounded,
          color: const Color(0xFF4338CA),
          titulo: 'Aviso de prueba',
          detalle: 'Si ve esta tarjeta, los avisos se muestran bien en este teléfono',
        );
      case 'VARIAS':
        return (
          icono: Icons.notifications_active_rounded,
          color: const Color(0xFF4338CA),
          titulo: '${a['cantidad']} tareas nuevas',
          detalle: 'Quedaron primero en el menú',
        );
      case 'VACIAS':
        return (icono: Icons.check_box_outline_blank_rounded, color: const Color(0xFF0F766E), titulo: _tituloTareaConteo(a), detalle: 'Auditoría de ubicaciones vacías');
      case 'SKU':
        return (icono: Icons.qr_code_2_rounded, color: const Color(0xFFB45309), titulo: _tituloTareaConteo(a), detalle: 'Conteo cíclico por SKU');
      default:
        return (icono: Icons.view_week_rounded, color: const Color(0xFF1D4ED8), titulo: _tituloTareaConteo(a), detalle: 'Conteo cíclico del pasillo');
    }
  }

  /// Se recoge solo al minuto con la app a la vista; la tarea sigue arriba en el menú con su contador
  void _programarOcultarAviso(Map<String, dynamic> aviso) {
    _timerOcultarAviso?.cancel();
    if (!_appEnPrimerPlano) return;   // con la pantalla apagada no se recoge: sigue ahí al volver
    _timerOcultarAviso = Timer(const Duration(seconds: 60), () {
      if (mounted && identical(_avisoNuevo, aviso)) {
        _marcarAvisoVisto(aviso);
        setState(() => _avisoNuevo = null);
      }
    });
  }

  /// El aviso queda "visto" (no se repite) recién cuando el operador lo abre, lo descarta o estuvo 1 minuto a la vista
  Future<void> _marcarAvisoVisto(Map? aviso) async {
    final ids = ((aviso?['_notifs'] as List?) ?? const []).map((e) => (e as num).toInt()).toList();
    if (ids.isNotEmpty) _marcarNotificacionesLeidas(ids);
    final claves = ((aviso?['_claves'] as List?) ?? const []).map((e) => e.toString()).toList();
    if (claves.isEmpty) return;
    _avisosVistos.addAll(claves);
    try {
      final prefs = await SharedPreferences.getInstance();
      final lista = _avisosVistos.toList();
      await prefs.setStringList(_claveAvisosVistos, lista.length > 300 ? lista.sublist(lista.length - 300) : lista);
    } catch (_) {}
  }

  /// Menú lateral → "Probar aviso": muestra una tarjeta de prueba (con vibración y bip) y revisa las tareas al tiro.
  void _probarAviso() {
    final prueba = <String, dynamic>{'tipo': 'PRUEBA', '_clave': 'P${DateTime.now().millisecondsSinceEpoch}', '_hora': DateTime.now()};
    HapticFeedback.vibrate();
    camara.avisoTarea();
    setState(() => _avisoNuevo = prueba);
    _programarOcultarAviso(prueba);
    _avisosPrimeraRevision = true;   // la próxima revisión vuelve a avisar todas las tareas pendientes
    _avisosMostrados.clear();
    Future.delayed(const Duration(seconds: 6), _revisarAvisos);
  }

  void _cerrarAviso() {
    _timerOcultarAviso?.cancel();
    _marcarAvisoVisto(_avisoNuevo);
    setState(() => _avisoNuevo = null);
  }

  /// Aviso flotante tipo notificación: tarjeta blanca con sombra, se desliza desde arriba.
  /// Deslizar hacia arriba o a un lado lo descarta; tocarlo o ABRIR lleva a la tarea.
  Widget _bannerAvisoTarea() {
    final a = _avisoNuevo!;
    final e = _estiloAviso(a);
    final hora = a['_hora'] is DateTime ? a['_hora'] as DateTime : DateTime.now();
    final hh = '${hora.hour.toString().padLeft(2, '0')}:${hora.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: GestureDetector(
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) < -150) _cerrarAviso();
          },
          onHorizontalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0).abs() > 250) _cerrarAviso();
          },
          child: Material(
            color: Colors.white,
            elevation: 10,
            shadowColor: const Color(0x550F172A),
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _abrirAviso(a),
              child: Container(
                decoration: BoxDecoration(border: Border(left: BorderSide(color: e.color, width: 4))),
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Icon(Icons.notifications_rounded, size: 14, color: e.color),
                    const SizedBox(width: 5),
                    const Expanded(
                      child: Text('LUDIPEK WMS · Tarea asignada',
                          style: TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                    ),
                    Text(hh, style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: _cerrarAviso,
                      customBorder: const CircleBorder(),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.close_rounded, size: 18, color: Color(0xFF94A3B8)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: e.color.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                      child: Icon(e.icono, color: e.color, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(e.titulo,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                        if (e.detalle.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(e.detalle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
                          ),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(
                      onPressed: _cerrarAviso,
                      style: TextButton.styleFrom(foregroundColor: const Color(0xFF64748B), visualDensity: VisualDensity.compact),
                      child: const Text('Más tarde'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      onPressed: () => _abrirAviso(a),
                      style: FilledButton.styleFrom(
                        backgroundColor: e.color,
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: const Text('Abrir', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Después de contar: vuelve a leer el avance de las tareas (sin esperar el minuto del menú)
  void _refrescarTareasConteo() {
    _tareasConteoLeidas = DateTime.now();
    Future.microtask(_cargarMisTareasConteo);
  }

  String _tituloTareaConteo(Map t) {
    switch ((t['tipo'] ?? '').toString()) {
      case 'VACIAS':
        return 'Auditar vacías · pasillo ${t['pasillo']}';
      case 'SKU':
        return 'Cíclico SKU ${t['sku']}';
      default:
        return 'Contar pasillo ${t['pasillo']}';
    }
  }

  Future<void> _abrirTareaConteo(Map t) async {
    final tipo = (t['tipo'] ?? 'PASILLO').toString();
    final int idxModulo = tipo == 'VACIAS' ? 6 : (tipo == 'SKU' ? 7 : 3);
    if (!_tienePermisoModulo(idxModulo)) {
      _notificar('Su usuario no tiene habilitado el módulo de esta tarea. Avise a su supervisor.', color: const Color(0xFFB91C1C));
      return;
    }
    if (t['estado'] == 'PENDIENTE') {
      try {
        await supabase.rpc('wms_actualizar_tarea_conteo', params: {'p_id': t['id'], 'p_estado': 'EN_PROCESO', 'p_usuario': _usuarioRf()});
      } catch (_) {}
    }
    final pasillo = (t['pasillo'] ?? '').toString();
    if (tipo == 'VACIAS') {
      setState(() {
        _tabActual = 6;
        _mostrarMenuCentral = false;
      });
      await _cargarUbicacionesVacias();
      if (mounted) setState(() => _pasilloFiltro = pasillo);
    } else if (tipo == 'SKU') {
      _abrirModulo(7);
      final sku = (t['sku'] ?? '').toString();
      _txtSkuCiclicoDirigido.text = sku;
      await _cargarUbicacionesSkuDirigido(skuForzado: sku);
    } else {
      _abrirModulo(3);
      setState(() => _cicloUbicacionCtrl.text = '$pasillo-');
      _notificar('Cuente cada ubicación con stock del pasillo $pasillo (${t['avance'] ?? 0} de ${t['total'] ?? 0} hechas).',
          color: const Color(0xFF4338CA));
    }
  }

  Future<void> _terminarTareaConteo(Map t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Terminó la tarea?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text('${_tituloTareaConteo(t)}\nAvance registrado: ${t['avance'] ?? 0} de ${t['total'] ?? 0}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('NO')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('SÍ, TERMINÉ')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await supabase.rpc('wms_actualizar_tarea_conteo', params: {'p_id': t['id'], 'p_estado': 'COMPLETADA', 'p_usuario': _usuarioRf()});
      _notificar('Tarea cerrada. ¡Gracias!', color: const Color(0xFF047857));
    } catch (e) {
      _notificar('No se pudo cerrar la tarea: ${_mensajeError(e)}', color: Colors.red);
    }
    await _cargarMisTareasConteo();
  }

  Widget _tarjetaMisTareasConteo() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF2FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF4338CA).withOpacity(0.4), width: 1.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.assignment_ind_rounded, color: Color(0xFF4338CA)),
            const SizedBox(width: 8),
            Expanded(
              child: Text('MIS TAREAS DE CONTEO (${_misTareasConteo.length})',
                  style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF4338CA))),
            ),
            IconButton(icon: const Icon(Icons.sync, size: 20), onPressed: _cargarMisTareasConteo),
          ]),
          ..._misTareasConteo.map((t) {
            final int total = (t['total'] as num?)?.toInt() ?? 0;
            final int avance = (t['avance'] as num?)?.toInt() ?? 0;
            return Container(
              margin: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
              child: ListTile(
                onTap: () => _abrirTareaConteo(t),
                title: Text(_tituloTareaConteo(t), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                    value: total == 0 ? 0.0 : (avance / total).clamp(0.0, 1.0).toDouble(),
                    minHeight: 6,
                    color: const Color(0xFF4338CA),
                    backgroundColor: const Color(0xFFE2E8F0),
                  ),
                  const SizedBox(height: 4),
                  Text('$avance de $total ubicaciones${t['estado'] == 'EN_PROCESO' ? ' · en proceso' : ''}',
                      style: const TextStyle(fontSize: 11.5)),
                ]),
                trailing: IconButton(
                  tooltip: 'Terminé',
                  icon: const Icon(Icons.task_alt_rounded, color: Color(0xFF047857)),
                  onPressed: () => _terminarTareaConteo(t),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  // FARMACIA (script 37) y ESTANTE-GIWI (script 41, provisorio): zonas únicas que también son picking
  bool _esUbicacionPicking(String u) {
    final x = u.trim().toUpperCase();
    return x == 'FARMACIA' || x == 'ESTANTE-GIWI' || RegExp(r'^[A-Z]-\d{2}-01$').hasMatch(x) || esUbicacionPickingPeru(x);
  }

  /// ¿[u] es picking para un SKU cuyo picking asignado es [fija]? Si el SKU pickea en una zona
  /// (ESTANTE-GIWI, FARMACIA), solo esa zona es picking: lo demás es almacenamiento aunque sea nivel 01.
  bool _esPickingParaSku(String u, String? fija) {
    final x = u.trim().toUpperCase();
    final f = (fija ?? '').trim().toUpperCase();
    if (f.isNotEmpty && !RegExp(r'^[A-Z]-\d{2}-01$').hasMatch(f)) return x == f;
    return _esUbicacionPicking(x);
  }

  bool _esUbicacionMerma(String u) {
    final x = u.trim().toUpperCase();
    return x == 'ZONA-MERMA' || RegExp(r'^ME-\d{2}-\d{2}$').hasMatch(x);
  }

  /// Destino sugerido: donde el SKU ya está en picking; si no, el nivel 01 de la misma columna del origen.
  String _destinoPickingPara(Map origen) {
    if ((_pickingFijoSku ?? '').isNotEmpty) return _pickingFijoSku!;
    if (_stockPickingSku.isNotEmpty) return (_stockPickingSku.first['codigo_ubicacion'] ?? '').toString().toUpperCase();
    final m = RegExp(r'^([A-Z])-(\d{2})-\d{2}$').firstMatch((origen['codigo_ubicacion'] ?? '').toString().toUpperCase());
    return m == null ? '' : '${m.group(1)}-${m.group(2)}-01';
  }

  String _claveBorrador(String modulo) =>
      'wms_borrador|${(usuarioActivo?['usuario'] ?? '').toString().toUpperCase()}|$bodegaActiva|$modulo';

  Map<String, dynamic>? _borradorVacias() {
    if (_vaciasVerificadas.isEmpty && _vaciasConHallazgoRojo.isEmpty) return null;
    return {
      'verificadas': _vaciasVerificadas.map((e) => e.toString()).toList(),
      'rojas': _vaciasConHallazgoRojo.map((e) => e.toString()).toList(),
      'detalle_rojas': _vaciasOcupadasDetalle.map((k, v) => MapEntry(k.toString(), v.toString())),
      'pasillo': _pasilloFiltro,
      'guardado': DateTime.now().toIso8601String(),
    };
  }

  Map<String, dynamic>? _borradorCiclicoSku() {
    if (_skuDirigidoActivo.isEmpty && _estadoAuditoriaPorId.isEmpty && _itemsAuditadosSkuMemoria.isEmpty) return null;
    return {
      'sku': _skuDirigidoActivo,
      'texto': _txtSkuCiclicoDirigido.text,
      'estados': _estadoAuditoriaPorId.map((k, v) => MapEntry('$k', v)),
      'motivos': _motivoIncidenciaPorId.map((k, v) => MapEntry('$k', v)),
      'items': _itemsAuditadosSkuMemoria.map((k, v) => MapEntry('$k', v)),
      'filas': _ubicacionesSkuDirigido,
      'guardado': DateTime.now().toIso8601String(),
    };
  }

  Future<void> _guardarBorradores() async {
    if (!_borradoresListos || usuarioActivo == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final borradores = {'VACIAS': _borradorVacias, 'CICLICO_SKU': _borradorCiclicoSku};
      for (final e in borradores.entries) {
        try {   // cada módulo por separado: si uno falla, el otro igual se guarda
          final datos = e.value();
          if (datos == null) {
            await prefs.remove(_claveBorrador(e.key));
          } else {
            await prefs.setString(_claveBorrador(e.key), jsonEncode(datos, toEncodable: (o) => o.toString()));
          }
        } catch (ex) {
          debugPrint('Trabajo en curso ${e.key}: $ex');
        }
      }
    } catch (e) {
      debugPrint('No se pudo guardar el trabajo en curso: $e');
    }
  }

  Future<void> _descartarBorrador(String modulo) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_claveBorrador(modulo));
    } catch (_) {}
  }

  Future<void> _confirmarDescartar(String nombre, VoidCallback limpiar) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Descartar el trabajo en curso?'),
        content: Text('Se borrará lo marcado en $nombre. Lo que ya envió no se ve afectado.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('NO')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true), child: const Text('DESCARTAR')),
        ],
      ),
    );
    if (ok == true && mounted) setState(limpiar);
  }

  /// Tarjeta en el menú: trabajo sin terminar, con acceso directo
  Widget? _tarjetaTrabajoEnCurso() {
    final items = <Widget>[];
    if (_vaciasVerificadas.isNotEmpty || _vaciasConHallazgoRojo.isNotEmpty) {
      items.add(ListTile(
        dense: true, contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.grid_off_rounded, color: Color(0xFF0F766E)),
        title: const Text('Ubicaciones vacías', style: TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${_vaciasVerificadas.length} confirmadas · ${_vaciasConHallazgoRojo.length} ocupadas'
            '${_pasilloFiltro != 'TODOS' ? ' · pasillo $_pasilloFiltro' : ''}'),
        trailing: IconButton(
          tooltip: 'Descartar', icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFF94A3B8)),
          onPressed: () => _confirmarDescartar('Ubicaciones vacías', () {
            _vaciasVerificadas.clear();
            _vaciasConHallazgoRojo.clear();
            _descartarBorrador('VACIAS');
          }),
        ),
        onTap: () => _abrirModulo(6),
      ));
    }
    if (_skuDirigidoActivo.isNotEmpty || _estadoAuditoriaPorId.isNotEmpty) {
      items.add(ListTile(
        dense: true, contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.qr_code_scanner_rounded, color: Color(0xFF6D28D9)),
        title: Text('Conteo por SKU ${_skuDirigidoActivo.isEmpty ? '' : _skuDirigidoActivo}',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${_estadoAuditoriaPorId.length} de ${_ubicacionesSkuDirigido.length} ubicaciones marcadas'),
        trailing: IconButton(
          tooltip: 'Descartar', icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFF94A3B8)),
          onPressed: () => _confirmarDescartar('el conteo por SKU', () {
            _estadoAuditoriaPorId.clear();
            _motivoIncidenciaPorId.clear();
            _itemsAuditadosSkuMemoria.clear();
            _ubicacionesSkuDirigido.clear();
            _txtSkuCiclicoDirigido.clear();
            _skuDirigidoActivo = '';
            _descartarBorrador('CICLICO_SKU');
          }),
        ),
        onTap: () => _abrirModulo(7),
      ));
    }
    if (items.isEmpty) return null;
    return _TarjetaMovil(
      borderColor: const Color(0xFF1D4ED8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.restore_rounded, color: Color(0xFF1D4ED8)),
          SizedBox(width: 8),
          Expanded(child: Text('TRABAJO EN CURSO', style: TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF1E3A8A)))),
        ]),
        const Text('Quedó guardado en este teléfono. Toque para continuar.', style: TextStyle(fontSize: 11.5, color: Color(0xFF475569))),
        ...items,
      ]),
    );
  }

  bool _tienePermisoModulo(int idx) {
    // Inventario por sede (script 83): Perú solo ve el suyo; el de Concepción solo existe en Concepción.
    final esPeru = esBodegaPeru(bodegaActiva);
    // Productos nuevos (22, script 128): solo en las bodegas de Perú (Bodega Peru, Céntrica y Trujillo).
    if (idx == 22) {
      if (!RegExp(r'PER[UÚ]|C[EÉ]NTRICA|TRUJILLO', caseSensitive: false).hasMatch(bodegaActiva)) return false;
    } else if (esPeru != (idx == 18)) {
      return false;
    }
    if (idx == 19 && !_esBodegaConcepcion) return false;
    // Concepción solo muestra sus módulos (lista _modulosConcepcion en main.dart), aunque el usuario sea ADMIN.
    if (_esBodegaConcepcion && !_TerminalRfScreenState._modulosConcepcion.contains(idx)) return false;
    // Temuco igual: solo su lista (_modulosTemuco en main.dart), aunque el usuario sea ADMIN (script 159).
    if (_esBodegaTemuco && !_TerminalRfScreenState._modulosTemuco.contains(idx)) return false;
    final rol = (usuarioActivo?['rol'] ?? '').toString().toUpperCase();
    if (rol.contains('ADMIN')) return true;
    final dynamic valorPermisos = usuarioActivo?['modulos_rf'] ?? usuarioActivo?['permisos_rf'];
    final raw = (valorPermisos is List ? valorPermisos.join(',') : (valorPermisos ?? '').toString())
        .toUpperCase()
        .replaceAll(RegExp(r'[\[\]"]'), '');
    final permisos = raw
        .split(RegExp(r'[,;]'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty && p != 'NULL')
        .toSet();
    // Inventario de Concepción: solo a quien se le libere. En Concepción, sin módulos asignados no se ve nada.
    if (idx == 19) return permisos.contains('APP_INVENTARIO_CCP');
    if ((_esBodegaConcepcion || _esBodegaTemuco) && permisos.isEmpty) return false;
    // Sin permisos configurados se mantiene el acceso completo (mismo criterio que el PC).
    if (permisos.isEmpty) return true;
    // Permisos nuevos (uno por módulo, script 31): si el usuario ya los tiene, mandan ellos
    if (permisos.any((p) => p.startsWith('APP_'))) {
      final codigo = _TerminalRfScreenState._permisoAppPorModulo[idx];
      return codigo == null || permisos.contains(codigo);
    }
    final requeridos = _TerminalRfScreenState._permisosRfPorModulo[idx] ?? const <String>[];
    return requeridos.isEmpty || requeridos.any(permisos.contains);
  }

  /// Cada orden se pickea en su módulo: OT (traslado) en Picking OT (12), -FA en Picking farmacia (5)
  /// y las OV normales en Picking normal (9).
  int _moduloPickingDeOrden(Map ov) {
    final n = (ov['numero_ov'] ?? '').toString().trim().toUpperCase();
    final c = (ov['canal_venta'] ?? '').toString().toUpperCase();
    if (n.startsWith('OT-')) return 12;
    if (n.endsWith('-FA') || c.contains('FARM')) return 5;
    return 9;
  }

  String _nombreModuloPicking(int idx) =>
      idx == 12 ? 'Picking OT (traslados)' : (idx == 5 ? 'Picking farmacia (-FA)' : 'Picking normal');

  /// Punto único de entrada a los módulos (menú central y menú lateral).
  void _abrirModulo(int idx, {bool desdeDrawer = false}) {
    if (desdeDrawer) Navigator.pop(context);
    if (!_tienePermisoModulo(idx)) {
      _notificar('Acceso restringido: su usuario no tiene permiso para este módulo.', color: const Color(0xFFB91C1C));
      return;
    }
    setState(() {
      _tabActual = idx;
      _mostrarMenuCentral = false;
    });
    if (idx == 5 || idx == 9 || idx == 12) {
      final modoFarmacia = idx != 9;
      _cargarOVsPendientes();
      // No se recarga si el operador ya tiene una orden de este módulo en curso (no perder lo pickeado)
      if (_lineasOvFarmacia.isEmpty || _moduloPickingDeOrden(_ovCabeceraActiva ?? const {}) != idx) {
        if (_lineasOvFarmacia.isNotEmpty) {
          setState(() {
            _lineasOvFarmacia = [];
            _ovCabeceraActiva = null;
            _otEstado = null;
            _txtBuscarOvPicking.clear();
          });
        }
        _cargarOvAsignadaAutomaticamente(modoFarmacia: modoFarmacia);
      } else {
        _cargarEstadoOt();
      }
    } else if (idx == 8) {
      _cargarOVsPendientes();
    } else if (idx == 6) {
      _cargarUbicacionesVacias();
    } else if (idx == 15) {
      _cargarOcupacion();
    } else if (idx == 16) {
      _cargarInvgen();
    } else if (idx == 17) {
      _cargarAql();
    } else if (idx == 20) {
      setState(() {
        _revOt = null;
        _revLpn = null;
        _revResultado = null;
        _revConteo.clear();
      });
      _revCargarOts();
    } else if (idx == 18 || idx == 19) {
      final pre = idx == 18 ? 'pe' : 'cc';
      if (pre != _invPre) {
        setState(() {
          _invPre = pre;
          _peEvento = null;
          _peTareas = [];
          _peTarea = null;
        });
      }
      _cargarPeru();
    } else if (idx == 10) {
      _cargarTrasladosCcp();
    } else if (idx == 13) {
      _cargarCargasCamion();
    } else if (idx == 14) {
      _cargarDespachos();
    } else if (idx == 1) {
      _cargarMisAlmacenamientos();
    } else if (idx == 3) {
      _verificarPermisoDepurar();
    }
  }

  /// "Mesa 3", "MESA-3", "3" -> "MESA 3" (null si no es una mesa válida)
  String? _normalizarMesa(String raw) {
    if (raw.toUpperCase().contains('FARMA')) return 'MESA FARMACIA';
    final m = RegExp(r'(\d{1,2})').firstMatch(raw.toUpperCase());
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    if (n < 1 || n > 20) return null;
    return 'MESA $n';
  }

  /// Pide la mesa: botones 1..6 o escanear el QR de la mesa.
  Future<String?> _pedirMesaPacking({required String titulo, String? subtitulo}) async {
    final eleccion = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.bold)),
        content: SizedBox(width: double.maxFinite, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (subtitulo != null) Text(subtitulo, style: const TextStyle(fontSize: 12.5)),
          const SizedBox(height: 12),
          SizedBox(
            height: 46,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, '__SCAN__'),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('ESCANEAR QR DE LA MESA'),
            ),
          ),
          const SizedBox(height: 12),
          const Text('o elija la mesa:', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: List.generate(_TerminalRfScreenState._cantidadMesasPacking, (i) => SizedBox(
            width: 76, height: 52,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'MESA ${i + 1}'),
              child: Text('${i + 1}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            ),
          ))),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('CANCELAR'))],
      ),
    );
    if (eleccion == null) return null;
    if (eleccion != '__SCAN__') return eleccion;
    final ctrl = TextEditingController();
    await _escanearParaCampo(ctrl, 'Escanear QR de la mesa');
    final mesa = _normalizarMesa(ctrl.text);
    if (mesa == null) {
      if (ctrl.text.trim().isNotEmpty) _notificar('El código "${ctrl.text}" no es una mesa de packing.', color: Colors.red);
      return null;
    }
    return mesa;
  }

  /// Usuario que se informa a las funciones del servidor (queda en kardex y auditoría).
  String _usuarioRf() => (usuarioActivo?['usuario'] ?? 'APP_RF').toString();

  String _nombreModuloActual() {
    const nombres = {0: 'RECEPCION', 1: 'ALMACENAMIENTO', 2: 'REABASTECIMIENTO', 3: 'STOCK_CONTEO', 4: 'MAESTRA',
                     5: 'PICKING_FARMACIA', 6: 'VACIAS', 7: 'CICLICO_SKU', 8: 'PACKING', 9: 'PICKING', 10: 'TRASLADOS_CCP',
                     11: 'CONSULTA_STOCK', 12: 'PICKING_OT', 13: 'CARGA_CAMION', 14: 'DESPACHO_EXPORT', 15: 'OCUPACION', 16: 'INVENTARIO_GENERAL', 17: 'CALIDAD_AQL', 18: 'INVENTARIO_PERU', 19: 'INVENTARIO_CCP', 20: 'REVISION_OT', 21: 'ETIQUETAS_LPN', 22: 'PRODUCTOS_NUEVOS', 23: 'DEVOLUCIONES'};
    return _mostrarMenuCentral ? 'MENU' : (nombres[_tabActual] ?? 'MODULO_$_tabActual');
  }

  String _mensajeError(Object e) {
    final m = e is PostgrestException ? e.message : e.toString();
    // La sesión del turno venció (o el supervisor la cerró): volver a pedir la contraseña
    if (m.contains('SESION_EXPIRADA') && !_saliendoPorSesion) {
      _saliendoPorSesion = true;
      Future.delayed(const Duration(milliseconds: 1500), () {
        usuarioActivo = null;
        if (mounted) {
          Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreenLudipek()));
        }
      });
      return 'Su sesión venció. Vuelva a ingresar su usuario y contraseña.';
    }
    if (esErrorDeConexion(e)) {
      registrarErrorApp(_nombreModuloActual(), m);
      return 'Sin conexión con el servidor (se cortó la señal WiFi o internet). '
          'Revise la señal y vuelva a intentar.';
    }
    if (!m.startsWith('WMS:')) {
      registrarErrorApp(_nombreModuloActual(), m);
    }
    return m.replaceFirst(RegExp(r'^WMS:\s*'), '');
  }

  void _notificar(String texto, {Color color = const Color(0xFF0F172A)}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(texto, style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: color,
        duration: const Duration(seconds: 3),
      ),
    );
  }
}
