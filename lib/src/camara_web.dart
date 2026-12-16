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
    // Foto tomada con la cámara del teléfono: lector nativo (Chrome Android) y, si no, ZXing
    leerFoto: async function (u8, formatos) {
      var blob = new Blob([u8]);
      if (hayNativo) {
        try {
          var sop = await window.BarcodeDetector.getSupportedFormats();
          var fs = String(formatos).split(',').filter(function (f) { return sop.indexOf(f) >= 0; });
          var det = fs.length ? new window.BarcodeDetector({ formats: fs }) : new window.BarcodeDetector();
          var bmp = await createImageBitmap(blob);
          var rs = await det.detect(bmp);
          var cx = bmp.width / 2, cy = bmp.height / 2, mejor = null, dm = Infinity;
          rs.forEach(function (r) {
            if (!r.rawValue) return;
            var b = r.boundingBox, dx = b.x + b.width / 2 - cx, dy = b.y + b.height / 2 - cy, d = dx * dx + dy * dy;
            if (d < dm) { dm = d; mejor = r; }
          });
          if (mejor) return mejor.rawValue;
        } catch (e) {}
      }
      if (window.ZXing && window.ZXing.BrowserMultiFormatReader) {
        var url = URL.createObjectURL(blob);
        try {
          var hints = new Map();
          if (window.ZXing.DecodeHintType) hints.set(window.ZXing.DecodeHintType.TRY_HARDER, true);
          var lector = new window.ZXing.BrowserMultiFormatReader(hints);
          var res = await lector.decodeFromImageUrl(url);
          if (res && res.getText) return res.getText();
        } catch (e) {
        } finally {
          URL.revokeObjectURL(url);
        }
      }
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
