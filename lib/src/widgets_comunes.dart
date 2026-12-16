// Consulta universal, escáner en vivo y tarjeta móvil.
// Parte de main.dart (se movió tal cual desde main.dart).
part of '../main.dart';

// =====================================================================
// 6. WIDGET MODAL DE ESCÁNER EN VIVO
// =====================================================================

class _ConsultaUniversalBottomSheet extends StatefulWidget {
  final String queryBusqueda;
  const _ConsultaUniversalBottomSheet({required this.queryBusqueda});

  @override
  State<_ConsultaUniversalBottomSheet> createState() => _ConsultaUniversalBottomSheetState();
}

class _ConsultaUniversalBottomSheetState extends State<_ConsultaUniversalBottomSheet> {
  bool _cargando = true;
  List< Map<String, dynamic> > _resultadosInv = [];
  List< Map<String, dynamic> > _resultadosRec = [];
  Map<String, dynamic>? _infoMaestra;

  @override
  void initState() {
    super.initState();
    _ejecutarBusqueda();
  }

  Future<void> _ejecutarBusqueda() async {
    final q = widget.queryBusqueda;
    try {
      // 1. Buscar en Maestra (para traer detalles físicos)
      final resM = await supabase.from('maestra_sku').select().or('sku.eq.$q,codigo_barras.eq.$q').limit(1);
      if (resM.isNotEmpty) _infoMaestra = resM.first;

      // 2. Buscar en Inventario en Piso (Racks) filtrado por la bodega activa
      final resInv = await supabase.from('bodega_inventario_ubicacion').select().or('codigo_ubicacion.ilike.%$q%,lpn.eq.$q,sku.eq.$q');
      _resultadosInv = List< Map<String, dynamic> >.from(resInv)
          .where((r) => _perteneceABodegaActiva(r))
          .toList();

      // 3. Buscar en Recepción Activa (Andén) filtrado por la bodega activa
      final resRec = await supabase.from('registro_recepcion').select().or('lpn.eq.$q,sku.eq.$q');
      _resultadosRec = List< Map<String, dynamic> >.from(resRec)
          .where((r) => _perteneceABodegaActiva(r))
          .toList();
      
    } catch (e) {
      debugPrint('Error en Consulta Universal: $e');
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: const BoxDecoration(
        color: Color(0xFFF1F5F9),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
            decoration: const BoxDecoration(
              color: Color(0xFF0F172A),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Row(
              children: [
                const Icon(Icons.manage_search_rounded, color: Colors.white, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('VISOR RAYOS-X • ${bodegaActiva.toUpperCase()}', style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10, fontWeight: FontWeight.bold)),
                      Text(widget.queryBusqueda, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
                IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(context)),
              ],
            ),
          ),
          
          if (_cargando)
            const Expanded(child: Center(child: CircularProgressIndicator(color: Color(0xFF1D4ED8))))
          else
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // TARJETA MAESTRA (Si aplica)
                  if (_infoMaestra != null) ...[
                    const Text('FICHA TÉCNICA DEL PRODUCTO', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE2E8F0)), boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)]),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${_infoMaestra!['descripcion']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Color(0xFF1E3A8A))),
                          const Divider(height: 20),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('EAN/GTIN:', style: TextStyle(color: Colors.grey[600])), Text('${_infoMaestra!['codigo_barras'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.bold))]),
                          const SizedBox(height: 6),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Marca:', style: TextStyle(color: Colors.grey[600])), Text('${_infoMaestra!['marca'] ?? 'ESTÁNDAR'}', style: const TextStyle(fontWeight: FontWeight.bold))]),
                          const SizedBox(height: 6),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Empaque:', style: TextStyle(color: Colors.grey[600])), Text('CAJA x${_infoMaestra!['multiplo'] ?? 1} ${_infoMaestra!['unidad_medida']}', style: const TextStyle(fontWeight: FontWeight.bold))]),
                          const SizedBox(height: 6),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Dimensiones:', style: TextStyle(color: Colors.grey[600])), Text('${_infoMaestra!['alto_cm'] ?? 0}x${_infoMaestra!['ancho_cm'] ?? 0}x${_infoMaestra!['largo_cm'] ?? 0} cm | ${_infoMaestra!['peso_kg'] ?? 0} kg', style: const TextStyle(fontWeight: FontWeight.bold))]),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // TARJETA STOCK EN RACKS
                  if (_resultadosInv.isNotEmpty) ...[
                    Row(
                      children: [
                        const Icon(Icons.warehouse_rounded, color: Color(0xFF047857), size: 18),
                        const SizedBox(width: 6),
                        Text('INVENTARIO EN PISO (${_resultadosInv.length} Registros)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF047857))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ..._resultadosInv.map((r) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFA7F3D0))),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('${r['codigo_ubicacion']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF065F46))),
                                  Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: const Color(0xFF10B981), borderRadius: BorderRadius.circular(6)), child: Text('${r['cantidad_unidades']} UN (${r['cajas']} CJ)', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11))),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text('SKU: ${r['sku']} | LPN: ${r['lpn'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                              Text('Lote: ${r['lote'] ?? 'S/L'} | Venc: ${normalizarFechaSql(r['fecha_vencimiento_cl']?.toString()) ?? 'S/F'}', style: const TextStyle(color: Color(0xFF475569), fontSize: 11)),
                            ],
                          ),
                        )),
                    const SizedBox(height: 14),
                  ],

                  // TARJETA RECEPCIONES
                  if (_resultadosRec.isNotEmpty) ...[
                    Row(
                      children: [
                        const Icon(Icons.local_shipping_rounded, color: Color(0xFFD97706), size: 18),
                        const SizedBox(width: 6),
                        Text('EN TRÁNSITO / ANDÉN (${_resultadosRec.length} LPNs)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFD97706))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ..._resultadosRec.map((r) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFDE68A))),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('${r['lpn']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF92400E))),
                                  Text('${r['unidades_totales']} UN (${r['cajas']} CJ)', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFB45309), fontSize: 12)),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text('SKU: ${r['sku']} | Lote: ${r['lote'] ?? 'S/L'}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 11)),
                              Text('Asignado a ASN/PO N°: ${r['asn_id'] ?? 'Ingreso Libre'}', style: const TextStyle(color: Color(0xFF475569), fontSize: 11)),
                            ],
                          ),
                        )),
                  ],

                  if (_infoMaestra == null && _resultadosInv.isEmpty && _resultadosRec.isEmpty)
                    Center(child: Padding(padding: const EdgeInsets.all(30), child: Text('No se encontraron registros activos en $bodegaActiva para esta consulta.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DialogoEscanerVivo extends StatefulWidget {
  final String titulo;
  const _DialogoEscanerVivo({required this.titulo});

  @override
  State<_DialogoEscanerVivo> createState() => _DialogoEscanerVivoState();
}

/// Escáner de cámara a pantalla completa (mismo uso que antes: showDialog<String> → valor leído o null).
/// Mejoras para lecturas de LPN, QR y códigos de caja:
///  · Cámara en alta resolución (1080p): lee etiquetas desde más lejos, donde el teléfono sí enfoca.
///  · Zoom con botones, barra o pellizco (se recuerda): conviene alejarse 20–30 cm y acercar con zoom.
///  · Solo los formatos que usamos (QR, Code128/GS1-128, DataMatrix, EAN/UPC, Code39, ITF): más rápido y sin lecturas raras.
///  · Lee en toda la imagen y, si hay varias etiquetas juntas, toma la más cercana al centro
///    (antes un código de barras largo que se salía un poco del recuadro se descartaba).
///  · ITF y Code39 (los que más se leen mal) deben leerse igual dos veces seguidas.
///  · En Chrome del celular usa además el lector nativo del teléfono (BarcodeDetector), mucho mejor para barras.
///  · Línea roja guía para alinear códigos de barra; vibración y sonido al leer; linterna.
class _DialogoEscanerVivoState extends State<_DialogoEscanerVivo> {
  static const _clavePrefZoom = 'escaner_zoom';
  static double? _zoomRecordado;

  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 200,
    facing: CameraFacing.back,
    cameraResolution: const Size(1920, 1080),
    formats: const [
      BarcodeFormat.qrCode,
      BarcodeFormat.code128,
      BarcodeFormat.dataMatrix,
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code39,
      BarcodeFormat.itf,
    ],
  );
  static const _formatosWeb = 'qr_code,code_128,data_matrix,ean_13,ean_8,upc_a,upc_e,code_39,itf';
  bool _detectado = false;
  bool _leyendoFoto = false;
  String? _lecturaPrevia;
  double _zoom = 0;
  double _zoomInicioPellizco = 0;
  double _zoomInicial = 0;
  bool _zoomInicialAplicado = false;
  String? _aviso;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_alCambiarCamara);
    _cargarZoom();
  }

  Future<void> _cargarZoom() async {
    double z = _zoomRecordado ?? 0;
    if (_zoomRecordado == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        z = prefs.getDouble(_clavePrefZoom) ?? 0;
      } catch (_) {}
    }
    _zoomInicial = z;
    if (mounted) setState(() => _zoom = z);
    _alCambiarCamara();
  }

  /// Cuando la cámara ya está funcionando se aplica el zoom recordado (antes no lo acepta).
  void _alCambiarCamara() {
    if (_zoomInicialAplicado || !_controller.value.isRunning) return;
    _zoomInicialAplicado = true;
    Future(() async {
      // En el navegador: enfoque continuo y más resolución (si el teléfono lo permite)
      if (camara.esNavegador) {
        await Future.delayed(const Duration(milliseconds: 300));
        try {
          await camara.mejorarCamara();
        } catch (_) {}
        // Lector nativo del teléfono en paralelo al de la app (el primero que lea, gana)
        if (camara.detectorNativo && mounted) {
          camara.leerNativo(_formatosWeb).then((v) {
            if (v != null && v.trim().isNotEmpty) _entregar(v);
          });
        }
      }
      if (_zoomInicial > 0 && mounted) await _ponerZoom(_zoomInicial, guardar: false);
    });
  }

  // Zoom y linterna van directo a la cámara (sin pasar por los chequeos del controlador, que en algunos
  // teléfonos quedaban en "no iniciado" y descartaban la orden sin avisar).
  Future<void> _ponerZoom(double z, {bool guardar = true}) async {
    final v = z.clamp(0.0, 1.0).toDouble();
    if (mounted) setState(() => _zoom = v);
    try {
      if (camara.esNavegador) {
        await camara.zoomCamara(v);
      } else {
        await MobileScannerPlatform.instance.setZoomScale(v);
      }
      if (mounted && _aviso != null) setState(() => _aviso = null);
    } catch (e) {
      if (mounted) setState(() => _aviso = 'Zoom no disponible: ${_textoError(e)}');
    }
    _zoomRecordado = v;
    if (guardar) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setDouble(_clavePrefZoom, v);
      } catch (_) {}
    }
  }

  void _alDetectar(BarcodeCapture capture) {
    if (_detectado) return;
    final candidatos = capture.barcodes.where((b) => (b.rawValue ?? '').trim().isNotEmpty).toList();
    if (candidatos.isEmpty) return;
    // Si hay varias etiquetas en la imagen, la más cercana al centro
    var elegido = candidatos.first;
    final s = capture.size;
    if (candidatos.length > 1 && s.width > 0 && s.height > 0) {
      var mejor = double.infinity;
      for (final b in candidatos) {
        if (b.corners.isEmpty) continue;
        final cx = b.corners.fold<double>(0, (a, o) => a + o.dx) / b.corners.length;
        final cy = b.corners.fold<double>(0, (a, o) => a + o.dy) / b.corners.length;
        final d = (cx - s.width / 2) * (cx - s.width / 2) + (cy - s.height / 2) * (cy - s.height / 2);
        if (d < mejor) {
          mejor = d;
          elegido = b;
        }
      }
    }
    // ITF y Code39 no traen dígito verificador obligatorio: se aceptan al leerse igual dos veces seguidas
    final dudoso = elegido.format == BarcodeFormat.itf || elegido.format == BarcodeFormat.code39;
    final clave = '${elegido.format.name}|${elegido.rawValue}';
    if (dudoso && _lecturaPrevia != clave) {
      _lecturaPrevia = clave;
      return;
    }
    _entregar(elegido.rawValue!);
  }

  void _entregar(String valor) {
    if (_detectado || !mounted) return;
    _detectado = true;
    camara.detenerNativo();
    HapticFeedback.mediumImpact();
    SystemSound.play(SystemSoundType.click);
    Navigator.of(context).pop(valor.trim().toUpperCase());
  }

  /// Foto con la cámara del propio teléfono (resolución completa y su enfoque): se lee el código en la foto.
  /// Sirve para etiquetas difíciles que la vista en vivo no alcanza a leer.
  Future<void> _leerConFotoDelTelefono() async {
    if (_leyendoFoto || _detectado) return;
    setState(() {
      _leyendoFoto = true;
      _aviso = null;
    });
    try {
      try {
        await _controller.stop();     // libera la cámara para la app de cámara del teléfono
      } catch (_) {}
      final foto = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 95);
      if (foto == null) {
        _reanudarCamara();
        return;
      }
      String? valor;
      if (camara.esNavegador) {
        valor = await camara.leerFoto(await foto.readAsBytes(), _formatosWeb);
      } else {
        final cap = await _controller.analyzeImage(foto.path);
        final lista = (cap?.barcodes ?? const <Barcode>[]).where((b) => (b.rawValue ?? '').trim().isNotEmpty).toList();
        if (lista.isNotEmpty) valor = lista.first.rawValue;
      }
      if (valor != null && valor.trim().isNotEmpty) {
        _entregar(valor);
        return;
      }
      if (mounted) setState(() => _aviso = 'No se encontró un código en la foto. Acérquese, que salga nítido y vuelva a intentar.');
      _reanudarCamara();
    } catch (e) {
      if (mounted) setState(() => _aviso = 'No se pudo usar la cámara del teléfono: ${_textoError(e)}');
      _reanudarCamara();
    } finally {
      if (mounted) setState(() => _leyendoFoto = false);
    }
  }

  void _reanudarCamara() {
    if (!mounted || _detectado) return;
    _zoomInicialAplicado = false;      // al volver, se aplican de nuevo zoom, enfoque y lector nativo
    _controller.start().catchError((_) {});
  }

  bool _linternaWeb = false;

  Future<void> _alternarLinterna() async {
    try {
      if (camara.esNavegador) {
        await camara.linternaCamara(!_linternaWeb);
        if (mounted) setState(() => _linternaWeb = !_linternaWeb);
      } else {
        await MobileScannerPlatform.instance.toggleTorch();
      }
      if (mounted && _aviso != null) setState(() => _aviso = null);
    } catch (e) {
      if (mounted) setState(() => _aviso = 'Linterna no disponible: ${_textoError(e)}');
    }
  }

  String _textoError(Object e) {
    if (e is MobileScannerException) return e.errorDetails?.message ?? e.errorCode.name;
    if (e is PlatformException) return e.message ?? e.code;
    return e.toString().replaceFirst('Exception: ', '');
  }

  @override
  void dispose() {
    _controller.removeListener(_alCambiarCamara);
    camara.detenerNativo();
    _controller.dispose();
    super.dispose();
  }

  Widget _botonZoom(String texto, double valor) {
    final activo = (_zoom - valor).abs() < 0.03;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Material(
        color: activo ? Colors.greenAccent : const Color(0xFF334155),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _ponerZoom(valor),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Text(texto, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14,
                color: activo ? Colors.black : Colors.white)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: EdgeInsets.zero,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(),
      child: SizedBox.expand(
        child: LayoutBuilder(builder: (context, c) {
          // Recuadro de lectura: ancho para códigos de barra, con alto suficiente para un QR
          final ancho = (c.maxWidth * 0.82).clamp(220.0, 520.0).toDouble();
          final alto = (ancho * 0.62).clamp(150.0, 320.0).toDouble();
          final centro = Offset(c.maxWidth / 2, c.maxHeight * 0.44);
          final ventana = Rect.fromCenter(center: centro, width: ancho, height: alto);
          return Stack(children: [
            Positioned.fill(
              child: GestureDetector(
                onScaleStart: (_) => _zoomInicioPellizco = _zoom,
                onScaleUpdate: (d) {
                  if (d.pointerCount < 2) return;
                  _ponerZoom(_zoomInicioPellizco + (d.scale - 1) * 0.35, guardar: false);
                },
                onScaleEnd: (_) => _ponerZoom(_zoom),
                child: MobileScanner(
                  controller: _controller,
                  onDetect: _alDetectar,
                  errorBuilder: (context, error, child) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('No se pudo abrir la cámara (${error.errorCode.name}). Revise el permiso de cámara de la app.',
                          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                    ),
                  ),
                ),
              ),
            ),
            // Oscurece fuera del recuadro
            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _MarcoEscaner(ventana)))),
            // Barra superior
            Positioned(
              top: 0, left: 0, right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
                  child: Row(children: [
                    Expanded(child: Text(widget.titulo,
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
                    // El ícono muestra el estado REAL de la linterna (lo informa la cámara)
                    ValueListenableBuilder<MobileScannerState>(
                      valueListenable: _controller,
                      builder: (context, st, _) {
                        final on = camara.esNavegador ? _linternaWeb : st.torchState == TorchState.on;
                        return IconButton(
                          tooltip: 'Linterna',
                          icon: Icon(on ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                              color: on ? Colors.yellowAccent : Colors.white, size: 28),
                          onPressed: _alternarLinterna,
                        );
                      },
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 30),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ]),
                ),
              ),
            ),
            // Indicación bajo el recuadro
            Positioned(
              top: ventana.bottom + 14, left: 24, right: 24,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Ponga la etiqueta dentro del recuadro.\nCódigo de barras: la línea roja a lo largo de las barras.\nSi no enfoca, aléjese un poco y use el zoom.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.35)),
                if (_aviso != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_aviso!, textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
              ]),
            ),
            // Zoom
            Positioned(
              left: 0, right: 0, bottom: 0,
              child: SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  color: Colors.black.withAlpha(150),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        onPressed: _leyendoFoto ? null : _leerConFotoDelTelefono,
                        icon: _leyendoFoto
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.photo_camera_rounded),
                        label: const Text('USAR LA CÁMARA DEL TELÉFONO (FOTO)', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      _botonZoom('Normal', 0),
                      _botonZoom('Zoom ×2', 0.15),
                      _botonZoom('Zoom ×3', 0.3),
                    ]),
                    Row(children: [
                      const Icon(Icons.zoom_out_rounded, color: Colors.white70),
                      Expanded(
                        child: Slider(
                          value: _zoom,
                          activeColor: Colors.greenAccent,
                          inactiveColor: Colors.white24,
                          onChanged: (v) => _ponerZoom(v, guardar: false),
                          onChangeEnd: (v) => _ponerZoom(v),
                        ),
                      ),
                      const Icon(Icons.zoom_in_rounded, color: Colors.white70),
                    ]),
                  ]),
                ),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}

/// Oscurece todo menos el recuadro de lectura y dibuja sus esquinas.
class _MarcoEscaner extends CustomPainter {
  final Rect ventana;
  _MarcoEscaner(this.ventana);

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(ventana, const Radius.circular(14));
    final fondo = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(r)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(fondo, Paint()..color = Colors.black.withAlpha(140));
    final p = Paint()
      ..color = Colors.greenAccent
      ..strokeWidth = 5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const l = 30.0;
    final a = ventana;
    for (final e in [
      [a.topLeft, const Offset(l, 0), const Offset(0, l)],
      [a.topRight, const Offset(-l, 0), const Offset(0, l)],
      [a.bottomLeft, const Offset(l, 0), const Offset(0, -l)],
      [a.bottomRight, const Offset(-l, 0), const Offset(0, -l)],
    ]) {
      canvas.drawLine(e[0], e[0] + e[1], p);
      canvas.drawLine(e[0], e[0] + e[2], p);
    }
    canvas.drawRRect(r, Paint()
      ..color = Colors.greenAccent.withAlpha(90)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke);
    // Línea guía tipo láser para alinear códigos de barra
    final y = ventana.center.dy;
    canvas.drawLine(Offset(ventana.left + 14, y), Offset(ventana.right - 14, y), Paint()
      ..color = Colors.redAccent.withAlpha(110)
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round);
    canvas.drawLine(Offset(ventana.left + 14, y), Offset(ventana.right - 14, y), Paint()
      ..color = Colors.redAccent
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(covariant _MarcoEscaner old) => old.ventana != ventana;
}

class _TarjetaMovil extends StatelessWidget {
  final Widget child;
  final Color borderColor;
  const _TarjetaMovil({required this.child, this.borderColor = const Color(0xFFE2E8F0)});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1E293B) : Colors.white;
    final bColor = isDark && borderColor == const Color(0xFFE2E8F0) ? const Color(0xFF334155) : borderColor;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: bColor),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: child,
    );
  }
}
