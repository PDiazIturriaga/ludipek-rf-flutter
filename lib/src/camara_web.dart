// Ajustes extra de cámara para el escáner cuando la app corre en el NAVEGADOR (Chrome en el celular).
// mobile_scanner no implementa zoom ni linterna en web; aquí se aplican directo a la cámara del navegador
// (MediaStreamTrack.applyConstraints). Si el teléfono/navegador no lo permite, se informa el motivo.
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:js_interop_unsafe';

bool get esNavegador => true;

const String _js = r'''
(function () {
  if (window.__ldpCam) return;
  function videos(root, out) {
    root.querySelectorAll('video').forEach(function (v) { out.push(v); });
    root.querySelectorAll('*').forEach(function (e) { if (e.shadowRoot) videos(e.shadowRoot, out); });
    return out;
  }
  function videoVivo() {
    var vs = videos(document, []).filter(function (v) {
      return v.srcObject && v.srcObject.getVideoTracks && v.srcObject.getVideoTracks().some(function (t) { return t.readyState === 'live'; });
    });
    return vs.length ? vs[vs.length - 1] : null;
  }
  function pista() {
    var v = videoVivo();
    if (!v) return null;
    return v.srcObject.getVideoTracks().filter(function (t) { return t.readyState === 'live'; })[0];
  }
  var hayNativo = typeof window.BarcodeDetector !== 'undefined';
  function caps(t) { try { return t.getCapabilities ? t.getCapabilities() : {}; } catch (e) { return {}; } }
  window.__ldpCam = {
    mejorar: async function () {
      var t = pista(); if (!t) return 'sin camara';
      var c = caps(t); var adv = [];
      if (c.focusMode && c.focusMode.indexOf('continuous') >= 0) adv.push({ focusMode: 'continuous' });
      try { if (adv.length) await t.applyConstraints({ advanced: adv }); } catch (e) {}
      // Más resolución: el lector lee etiquetas desde más lejos (donde el teléfono sí enfoca)
      // Con el lector nativo del teléfono conviene 1080p (barras finas); con el de la app, 720p (más liviano)
      try {
        if (hayNativo && c.width && c.width.max >= 1920) await t.applyConstraints({ width: { ideal: 1920 }, height: { ideal: 1080 } });
        else if (c.width && c.width.max >= 1280) await t.applyConstraints({ width: { ideal: 1280 }, height: { ideal: 720 } });
      } catch (e) {}
      return 'ok';
    },
    nativo: function () { return hayNativo; },
    // Lector nativo del teléfono (Chrome Android): lee hasta encontrar un código o hasta detener()
    leer: async function (formatos) {
      if (!hayNativo) return '';
      var sop = [];
      try { sop = await window.BarcodeDetector.getSupportedFormats(); } catch (e) { return ''; }
      var fs = String(formatos).split(',').filter(function (f) { return sop.indexOf(f) >= 0; });
      if (!fs.length) return '';
      var det;
      try { det = new window.BarcodeDetector({ formats: fs }); } catch (e) { return ''; }
      var yo = window.__ldpCam._gen = (window.__ldpCam._gen || 0) + 1;
      var previo = null;
      while (window.__ldpCam._gen === yo) {
        var v = videoVivo();
        if (v && v.readyState >= 2 && v.videoWidth) {
          try {
            var rs = await det.detect(v);
            var cx = v.videoWidth / 2, cy = v.videoHeight / 2, mejor = null, dm = Infinity;
            rs.forEach(function (r) {
              if (!r.rawValue) return;
              var b = r.boundingBox, dx = b.x + b.width / 2 - cx, dy = b.y + b.height / 2 - cy, d = dx * dx + dy * dy;
              if (d < dm) { dm = d; mejor = r; }
            });
            if (mejor) {
              var clave = mejor.format + '|' + mejor.rawValue;
              var dudoso = mejor.format === 'itf' || mejor.format === 'code_39';
              if (!dudoso || previo === clave) { window.__ldpCam._gen++; return mejor.rawValue; }
              previo = clave;
            }
          } catch (e) {}
        }
        await new Promise(function (r) { setTimeout(r, 80); });
      }
      return '';
    },
    detener: function () { window.__ldpCam._gen = (window.__ldpCam._gen || 0) + 1; },
    // Foto tomada con la cámara del teléfono. Una foto trae 8–12 MP, el código ocupa una parte chica y a veces
    // viene girada: se prueba a varios tamaños, girada 90° y recortando el centro, con el lector nativo
    // (Chrome Android) y con ZXing. Devuelve el primer código que encuentre.
    leerFoto: async function (u8, formatos) {
      var blob = new Blob([u8], { type: 'image/jpeg' });
      var bmp;
      try { bmp = await createImageBitmap(blob, { imageOrientation: 'from-image' }); }
      catch (e) { try { bmp = await createImageBitmap(blob); } catch (e2) { return ''; } }
      var det = null;
      if (hayNativo) {
        try {
          var sop = await window.BarcodeDetector.getSupportedFormats();
          var fs = String(formatos).split(',').filter(function (f) { return sop.indexOf(f) >= 0; });
          det = fs.length ? new window.BarcodeDetector({ formats: fs }) : new window.BarcodeDetector();
        } catch (e) { det = null; }
      }
      var Z = window.ZXing, zLector = null, zHints = null;
      if (Z && Z.MultiFormatReader && Z.HTMLCanvasElementLuminanceSource) {
        try {
          zHints = new Map();
          if (Z.DecodeHintType) zHints.set(Z.DecodeHintType.TRY_HARDER, true);
          zLector = new Z.MultiFormatReader();
          zLector.setHints(zHints);
        } catch (e) { zLector = null; }
      }
      // lienzo con la foto escalada (lado mayor = lado), opcionalmente girada y/o recortada al centro
      function lienzo(lado, girar, recorte) {
        var sw = bmp.width, sh = bmp.height, sx = 0, sy = 0;
        if (recorte) { sx = sw * (1 - recorte) / 2; sy = sh * (1 - recorte) / 2; sw = sw * recorte; sh = sh * recorte; }
        var k = Math.min(1, lado / Math.max(sw, sh));
        var w = Math.max(1, Math.round(sw * k)), h = Math.max(1, Math.round(sh * k));
        var cv = document.createElement('canvas');
        cv.width = girar ? h : w; cv.height = girar ? w : h;
        var cx = cv.getContext('2d', { willReadFrequently: true });
        if (girar) { cx.translate(h, 0); cx.rotate(Math.PI / 2); }
        cx.drawImage(bmp, sx, sy, sw, sh, 0, 0, w, h);
        return cv;
      }
      async function probar(cv) {
        if (det) {
          try {
            var rs = await det.detect(cv);
            var cxm = cv.width / 2, cym = cv.height / 2, mejor = null, dm = Infinity;
            rs.forEach(function (r) {
              if (!r.rawValue) return;
              var b = r.boundingBox, dx = b.x + b.width / 2 - cxm, dy = b.y + b.height / 2 - cym, d = dx * dx + dy * dy;
              if (d < dm) { dm = d; mejor = r; }
            });
            if (mejor) return mejor.rawValue;
          } catch (e) {}
        }
        if (zLector) {
          var bins = [Z.HybridBinarizer, Z.GlobalHistogramBinarizer].filter(Boolean);
          for (var i = 0; i < bins.length; i++) {
            try {
              var fuente = new Z.HTMLCanvasElementLuminanceSource(cv);
              var res = zLector.decode(new Z.BinaryBitmap(new bins[i](fuente)), zHints);
              if (res && res.getText && res.getText()) return res.getText();
            } catch (e) {} finally { try { zLector.reset(); } catch (e) {} }
          }
        }
        return '';
      }
      var intentos = [
        [1600, false, 0], [2400, false, 0], [1000, false, 0], [1600, false, 0.55], [1200, false, 0.35],
        [1600, true, 0], [1000, true, 0], [1600, true, 0.55], [700, false, 0]];
      for (var j = 0; j < intentos.length; j++) {
        var it = intentos[j];
        var v = await probar(lienzo(it[0], it[1], it[2]));
        if (v) { try { bmp.close(); } catch (e) {} return v; }
      }
      try { bmp.close(); } catch (e) {}
      return '';
    },
    zoom: async function (f) {
      var t = pista(); if (!t) throw new Error('la cámara todavía no está lista');
      var c = caps(t);
      if (!c.zoom) throw new Error('este teléfono no permite zoom desde el navegador');
      var z = c.zoom.min + (c.zoom.max - c.zoom.min) * f;
      if (c.zoom.step) z = Math.round(z / c.zoom.step) * c.zoom.step;
      await t.applyConstraints({ advanced: [{ zoom: z }] });
      return String(z);
    },
    linterna: async function (on) {
      var t = pista(); if (!t) throw new Error('la cámara todavía no está lista');
      var c = caps(t);
      if (!c.torch) throw new Error('este teléfono no permite usar la linterna desde el navegador');
      await t.applyConstraints({ advanced: [{ torch: !!on }] });
      return on ? 'on' : 'off';
    }
  };
})();
''';

JSObject _cam() {
  if (!globalContext.has('__ldpCam')) {
    globalContext.callMethod<JSAny?>('eval'.toJS, _js.toJS);
  }
  return globalContext['__ldpCam'] as JSObject;
}

Future<void> _llamar(String metodo, [JSAny? arg]) async {
  final JSPromise<JSAny?> p = _cam().callMethod<JSPromise<JSAny?>>(metodo.toJS, arg);
  try {
    await p.toDart;
  } catch (e) {
    // Mensaje del navegador sin el "Error: " del principio
    final s = e.toString().replaceFirst(RegExp(r'^(Error|JavaScriptError|DOMException)[: ]*'), '');
    throw Exception(s);
  }
}

Future<void> mejorarCamara() => _llamar('mejorar');

Future<void> zoomCamara(double fraccion) => _llamar('zoom', fraccion.toJS);

Future<void> linternaCamara(bool prender) => _llamar('linterna', prender.toJS);

/// true si el navegador trae el lector de códigos del teléfono (Chrome en Android).
bool get detectorNativo {
  try {
    return _cam().callMethod<JSAny?>('nativo'.toJS).dartify() == true;
  } catch (_) {
    return false;
  }
}

/// Lee con el lector nativo hasta encontrar un código (null si se detuvo o no hay lector).
Future<String?> leerNativo(String formatos) async {
  try {
    final p = _cam().callMethod<JSPromise<JSAny?>>('leer'.toJS, formatos.toJS);
    final r = (await p.toDart).dartify();
    return (r is String && r.isNotEmpty) ? r : null;
  } catch (_) {
    return null;
  }
}

void detenerNativo() {
  try {
    _cam().callMethod<JSAny?>('detener'.toJS);
  } catch (_) {}
}

/// Lee el código de una foto (bytes JPG/PNG). null si no encontró ninguno.
Future<String?> leerFoto(Uint8List bytes, String formatos) async {
  try {
    final p = _cam().callMethod<JSPromise<JSAny?>>('leerFoto'.toJS, bytes.toJS, formatos.toJS);
    final r = (await p.toDart).dartify();
    return (r is String && r.isNotEmpty) ? r : null;
  } catch (_) {
    return null;
  }
}

/// Recarga la página para tomar la versión nueva de la app.
void recargarApp() {
  try {
    globalContext.callMethod<JSAny?>('eval'.toJS, 'location.reload()'.toJS);
  } catch (_) {}
}

/// Aviso de tarea nueva: vibra (Chrome en Android) y suena un "bip" doble. Si el navegador no lo permite, no pasa nada.
void avisoTarea() {
  try {
    globalContext.callMethod<JSAny?>('eval'.toJS, r'''
(function () {
  try { if (navigator.vibrate) navigator.vibrate([300, 150, 300, 150, 500]); } catch (e) {}
  try {
    var C = window.AudioContext || window.webkitAudioContext;
    if (!C) return;
    var ctx = window.__ldpAudio || (window.__ldpAudio = new C());
    if (ctx.state === 'suspended') ctx.resume();
    [0, 0.25].forEach(function (t0) {
      var o = ctx.createOscillator(), g = ctx.createGain();
      o.type = 'sine'; o.frequency.value = 880;
      g.gain.setValueAtTime(0.0001, ctx.currentTime + t0);
      g.gain.exponentialRampToValueAtTime(0.35, ctx.currentTime + t0 + 0.02);
      g.gain.exponentialRampToValueAtTime(0.0001, ctx.currentTime + t0 + 0.18);
      o.connect(g); g.connect(ctx.destination);
      o.start(ctx.currentTime + t0); o.stop(ctx.currentTime + t0 + 0.2);
    });
  } catch (e) {}
})();
'''.toJS);
  } catch (_) {}
}

/// "Atrás" del teléfono en Chrome: index.html lo intercepta y llama a esta función (null = nadie escucha).
void interceptarAtras(Future<void> Function()? alVolver) {
  try {
    if (alVolver == null) {
      globalContext['__ldpAtras'] = null;
    } else {
      final f = alVolver;
      globalContext['__ldpAtras'] = (() {
        f();
      }).toJS;
    }
  } catch (_) {}
}

/// El usuario confirmó salir: se deja de interceptar el "atrás" y se vuelve atrás en el navegador.
void salirDeLaApp() {
  try {
    globalContext.callMethod<JSAny?>('__ldpSalir'.toJS);
  } catch (_) {}
}
