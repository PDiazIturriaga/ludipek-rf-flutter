// ignore_for_file: invalid_use_of_protected_member
// Consultor universal (botón flotante).
// Parte de main.dart: métodos de la pantalla principal (_TerminalRfScreenState) movidos tal cual.
// Los datos (campos) de este módulo siguen declarados en main.dart.
part of '../main.dart';

extension _RfConsultaUniversal on _TerminalRfScreenState {
  // ===================================================================
  // CONSULTOR UNIVERSAL (BOTÓN FLOTANTE)
  // ===================================================================
  Future<void> _abrirConsultaUniversal() async {
    final rawScan = await showDialog<String>(
      context: context,
      builder: (_) => const _DialogoEscanerVivo(titulo: 'CONSULTA UNIVERSAL (Ej: A-01-02, LPN o SKU)'),
    );

    if (rawScan == null || rawScan.trim().isEmpty) return;

    String queryStr = _normalizarRackOCodigo(rawScan);

    // Si escaneó un EAN puro de 8 a 14 dígitos, mapearlo a SKU
    if (RegExp(r'^\d{8,14}$').hasMatch(queryStr)) {
      try {
        final rCb = await supabase.from('maestra_sku').select('sku').eq('codigo_barras', queryStr).limit(1);
        if (rCb.isNotEmpty) queryStr = rCb.first['sku'].toString().toUpperCase();
      } catch (_) {}
    }

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ConsultaUniversalBottomSheet(queryBusqueda: queryStr),
    );
  }

  Widget _construirVistaMaestra() {
    // Pantalla propia (rf_maestra_movil.dart): reconoce el SKU, trae los datos de la OC y maneja los empaques.
    return _MaestraMovil(notificar: _notificar, mensajeError: _mensajeError);
  }

  Widget _construirDrawer() {
    final isDark = themeNotifier.value == ThemeMode.dark;
    final nombreUsuario = (usuarioActivo?['nombre_completo'] ??
            usuarioActivo?['nombre'] ??
            usuarioActivo?['usuario'] ??
            'OPERARIO BODEGA')
        .toString()
        .toUpperCase();
    final rolUsuario = (usuarioActivo?['rol'] ?? 'OPERADOR').toString().toUpperCase();
    final bodegaUsuarioDb = (usuarioActivo?['bodega'] ?? 'Bodega Santiago').toString().toUpperCase();
    // Un usuario de Perú (Céntrica, Trujillo o el inventario Perú) opera solo su bodega, aunque sea ADMIN
    final bool esUsuarioDePeru = bodegaUsuarioDb.replaceAll('Ú', 'U').startsWith('BODEGA PERU');
    final bool puedeCambiarBodega = !esUsuarioDePeru &&
        (rolUsuario.contains('ADMIN') || bodegaUsuarioDb.contains('AMBAS') || bodegaUsuarioDb.contains('TODAS'));

    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          UserAccountsDrawerHeader(
            decoration: const BoxDecoration(color: Color(0xFF0F172A)),
            accountName: Text(
              nombreUsuario,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            accountEmail: Text('Rol: $rolUsuario | $bodegaActiva'),
            currentAccountPicture: const CircleAvatar(
              backgroundColor: Color(0xFF1D4ED8),
              child: Icon(Icons.pets_rounded, color: Colors.white, size: 38),
            ),
          ),
          if (puedeCambiarBodega)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: DropdownButtonFormField<String>(
                value: bodegaActiva,
                decoration: const InputDecoration(
                  labelText: 'Cambiar Bodega (Modo Admin)',
                  prefixIcon: Icon(Icons.warehouse_rounded, size: 18, color: Color(0xFF1D4ED8)),
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'Bodega Santiago',
                    child: Text('Bodega Santiago', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                  DropdownMenuItem(
                    value: 'Bodega Concepcion',
                    child: Text('Bodega Concepcion', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                  DropdownMenuItem(
                    value: 'Bodega Peru Centrica',
                    child: Text('Perú · Céntrica', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                  DropdownMenuItem(
                    value: 'Bodega Peru Trujillo',
                    child: Text('Perú · Trujillo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                  DropdownMenuItem(
                    value: 'Bodega Temuco',
                    child: Text('Bodega Temuco', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                  DropdownMenuItem(
                    value: 'Bodega Peru',
                    child: Text('Bodega Perú', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ],
                onChanged: (nuevaBod) {
                  if (nuevaBod != null && nuevaBod != bodegaActiva) {
                    setState(() {
                      bodegaActiva = nuevaBod;
                      _mostrarMenuCentral = true;     // cada bodega ve sus propios módulos
                      _resultadosConsulta.clear();
                      _ubicacionesFefoPicking.clear();
                      _stockFefoSeleccionado = null;
                      _ubicacionesSkuDirigido.clear();
                    });
                    _cargarMaestraUbicaciones();
                    _cargarUbicacionesVacias();
                    _cargarAsnsActivos();
                    _cargarOVsPendientes();
                    Navigator.pop(context);
                    _notificar('Cambiado a $bodegaActiva', color: const Color(0xFF047857));
                  }
                },
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock_outline_rounded, size: 18, color: Color(0xFF475569)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'BODEGA FIJA: ${bodegaActiva.toUpperCase()}',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.grid_view_rounded, color: Color(0xFF1D4ED8)),
            title: const Text('Menú Principal', style: TextStyle(fontWeight: FontWeight.bold)),
            onTap: () {
              setState(() => _mostrarMenuCentral = true);
              Navigator.pop(context);
            },
          ),
          const Divider(),
          for (final inv in const [18, 19])
            if (_tienePermisoModulo(inv))
              ListTile(
                leading: const Icon(Icons.inventory_rounded, color: Color(0xFFB91C1C)),
                title: Text(inv == 18 ? 'Inventario Perú' : 'Inventario Concepción',
                    style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.bold)),
                onTap: () => _abrirModulo(inv, desdeDrawer: true),
              ),
          if (_recibeTraslados && _tienePermisoModulo(10))
            ListTile(
              leading: const Icon(Icons.local_shipping_rounded, color: Color(0xFF0F766E)),
              title: const Text('Recibir traslados de Santiago', style: TextStyle(color: Color(0xFF0F766E), fontWeight: FontWeight.bold)),
              onTap: () => _abrirModulo(10, desdeDrawer: true),
            ),
          if (_tienePermisoModulo(0))
          ListTile(
            leading: const Icon(Icons.inventory_2_rounded, color: Color(0xFF1D4ED8)),
            title: const Text('Recepción en Andén'),
            onTap: () => _abrirModulo(0, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(1))
          ListTile(
            leading: const Icon(Icons.warehouse_rounded, color: Color(0xFF047857)),
            title: const Text('Almacenamiento (Paso a Paso)'),
            onTap: () => _abrirModulo(1, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(2))
          ListTile(
            leading: const Icon(Icons.move_down_rounded, color: Color(0xFF0D9488)),
            title: const Text('Movimiento a Picking (FEFO)'),
            onTap: () => _abrirModulo(2, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(3))
          ListTile(
            leading: const Icon(Icons.fact_check_rounded, color: Color(0xFF4338CA)),
            title: const Text('Stock y Conteo Cíclico'),
            onTap: () => _abrirModulo(3, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(4))
          ListTile(
            leading: const Icon(Icons.list_alt_rounded, color: Color(0xFFB45309)),
            title: const Text('Maestra de Productos'),
            onTap: () => _abrirModulo(4, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(9))
          ListTile(
                leading: const Icon(Icons.shopping_cart_checkout_rounded, color: Color(0xFF0284C7)),
                title: const Text(
                  'Picking Normal (OV Estándar)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                selected: _tabActual == 9,
                onTap: () => _abrirModulo(9, desdeDrawer: true),
              ),
          if (_tienePermisoModulo(5))
          ListTile(
                leading: const Icon(Icons.medical_services_outlined, color: Color(0xFFD97706)),
                title: const Text(
                  'Picking Farmacia (-FA)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                selected: _tabActual == 5,
                onTap: () => _abrirModulo(5, desdeDrawer: true),
              ),
          if ((!_esBodegaConcepcion) && _tienePermisoModulo(12))
            ListTile(
              leading: const Icon(Icons.move_up_rounded, color: Color(0xFF6D28D9)),
              title: const Text('Picking OT (Traslados)', style: TextStyle(fontWeight: FontWeight.bold)),
              selected: _tabActual == 12,
              onTap: () => _abrirModulo(12, desdeDrawer: true),
            ),
          if (_tienePermisoModulo(13))
          ListTile(
            leading: const Icon(Icons.local_shipping_outlined, color: Color(0xFF0E7490)),
            title: const Text('Carga de camión', style: TextStyle(fontWeight: FontWeight.bold)),
            selected: _tabActual == 13,
            onTap: () => _abrirModulo(13, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(14))
          ListTile(
            leading: const Icon(Icons.flight_takeoff_rounded, color: Color(0xFFBE185D)),
            title: const Text('Despacho exportación', style: TextStyle(fontWeight: FontWeight.bold)),
            selected: _tabActual == 14,
            onTap: () => _abrirModulo(14, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(16))
          ListTile(
            leading: const Icon(Icons.inventory_rounded, color: Color(0xFF4338CA)),
            title: const Text('Inventario general', style: TextStyle(fontWeight: FontWeight.bold)),
            selected: _tabActual == 16,
            onTap: () => _abrirModulo(16, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(17))
          ListTile(
            leading: const Icon(Icons.fact_check_rounded, color: Color(0xFFEA580C)),
            title: const Text('Auditoría de calidad AQL', style: TextStyle(fontWeight: FontWeight.bold)),
            selected: _tabActual == 17,
            onTap: () => _abrirModulo(17, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(20))
          ListTile(
            leading: const Icon(Icons.playlist_add_check_rounded, color: Color(0xFF0F766E)),
            title: const Text('Revisión de pallets OT', style: TextStyle(fontWeight: FontWeight.bold)),
            selected: _tabActual == 20,
            onTap: () => _abrirModulo(20, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(21))
          ListTile(
            leading: const Icon(Icons.print_rounded, color: Color(0xFF1D4ED8)),
            title: const Text('Etiquetas LPN', style: TextStyle(fontWeight: FontWeight.bold)),
            selected: _tabActual == 21,
            onTap: () => _abrirModulo(21, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(22))
          ListTile(
            leading: const Icon(Icons.add_box_rounded, color: Color(0xFF7C3AED)),
            title: const Text('Productos nuevos', style: TextStyle(fontWeight: FontWeight.bold)),
            selected: _tabActual == 22,
            onTap: () => _abrirModulo(22, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(23))
          ListTile(
            leading: const Icon(Icons.assignment_return_rounded, color: Color(0xFFB45309)),
            title: const Text('Devoluciones', style: TextStyle(fontWeight: FontWeight.bold)),
            selected: _tabActual == 23,
            onTap: () => _abrirModulo(23, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(15))
          ListTile(
            leading: const Icon(Icons.stacked_bar_chart_rounded, color: Color(0xFF1E40AF)),
            title: const Text('Ocupación de bodega', style: TextStyle(fontWeight: FontWeight.bold)),
            selected: _tabActual == 15,
            onTap: () => _abrirModulo(15, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(8))
          ListTile(
            leading: const Icon(Icons.inventory_rounded, color: Color(0xFF0F766E)),
            title: const Text('Auditoría Packing y LPN', style: TextStyle(color: Color(0xFF0F766E), fontWeight: FontWeight.bold)),
            onTap: () => _abrirModulo(8, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(7))
          ListTile(
            leading: const Icon(Icons.track_changes_rounded, color: Color(0xFF6D28D9)),
            title: const Text('Cíclico Dirigido por SKU', style: TextStyle(color: Color(0xFF6D28D9), fontWeight: FontWeight.bold)),
            onTap: () => _abrirModulo(7, desdeDrawer: true),
          ),
          if (_tienePermisoModulo(6))
          ListTile(
            leading: const Icon(Icons.check_box_outline_blank_rounded, color: Color(0xFF334155)),
            title: const Text('Ubicaciones Vacías', style: TextStyle(fontWeight: FontWeight.bold)),
            onTap: () => _abrirModulo(6, desdeDrawer: true),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.bug_report_outlined, color: Color(0xFFB91C1C)),
            title: const Text('Reportar un problema de la app', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: const Text('Algo no funciona, un error o una idea', style: TextStyle(fontSize: 11)),
            onTap: () {
              Navigator.pop(context);
              _dialogoReportarProblemaApp();
            },
          ),
          ListTile(
            leading: const Icon(Icons.list_alt_rounded, color: Color(0xFF475569)),
            title: const Text('Mis reportes'),
            onTap: () {
              Navigator.pop(context);
              _verMisReportes();
            },
          ),
          const Divider(),
          SwitchListTile(
            secondary: Icon(isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded),
            title: const Text('Modo Oscuro'),
            value: isDark,
            onChanged: (val) {
              themeNotifier.value = val ? ThemeMode.dark : ThemeMode.light;
            },
          ),
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined, color: Color(0xFF4338CA)),
            title: const Text('Probar aviso'),
            subtitle: Text('v$kVersionApp · $_avisosDiagnostico', style: const TextStyle(fontSize: 11)),
            onTap: () {
              Navigator.of(context).pop();   // cierra el menú lateral
              _probarAviso();
            },
          ),
          ListTile(
            leading: const Icon(Icons.key_rounded, color: Color(0xFF1D4ED8)),
            title: const Text('Cambiar mi clave'),
            onTap: () {
              Navigator.of(context).pop();   // cierra el menú lateral
              dialogoCambiarClave(context, usuario: _usuarioRf());
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.red),
            title: const Text('Cerrar Sesión', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
            onTap: () {
              usuarioActivo = null;
              () async {   // cierra la sesión en el servidor
                try { await supabase.rpc('wms_cerrar_sesion'); } catch (_) {}
              }();
              Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreenLudipek()));
            },
          ),
          const Padding(
            padding: EdgeInsets.all(16.0),
            child: Text('LUDIPEK WMS v1.0.0+1', style: TextStyle(color: Colors.grey, fontSize: 10), textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }

  /// Construye SOLO la vista activa (antes se construían las 10 en cada setState).
  Widget _vistaPorIndice(int idx) {
    switch (idx) {
      case 0: return _construirVistaRecepcion();
      case 1: return _construirVistaPutaway();
      case 2: return _construirVistaPickingFefo();
      case 3: return _construirVistaConsulta();
      case 4: return _construirVistaMaestra();
      case 5: return _construirVistaPickingFarmacia();
      case 6: return _construirVistaVacias();
      case 7: return _construirVistaCiclicoPorSku();
      case 8: return _construirVistaAuditoriaPackingLpn();
      case 9: return _construirVistaPickingNormal(); // Picking Estándar separado de Farmacia
      case 10: return _construirVistaTrasladosCcp();
      case 11: return _construirVistaConsultaStock();
      case 12: return _construirVistaPickingOt();
      case 13: return _construirVistaCargaCamion();
      case 14: return _construirVistaDespacho();
      case 15: return _construirVistaOcupacion();
      case 16: return _construirVistaInventarioGeneral();
      case 17: return _construirVistaAql();
      case 20: return _construirVistaRevisionOt();
      case 21: return _EtiquetasLpn(notificar: _notificar, mensajeError: _mensajeError);
      case 22: return _ProductosNuevosPeru(notificar: _notificar, mensajeError: _mensajeError);
      case 23: return _DevolucionesRf(notificar: _notificar, mensajeError: _mensajeError);   // script 154
      case 18: return _construirVistaPeru();
      case 19: return _construirVistaPeru();
      default: return _construirMenuCentral();
    }
  }
}
