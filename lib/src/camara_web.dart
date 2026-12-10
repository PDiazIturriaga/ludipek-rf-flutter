// Ajustes extra de cámara para el escáner cuando la app corre en el NAVEGADOR (Chrome en el celular).
// mobile_scanner no implementa zoom ni linterna en web; aquí se aplican directo a la cámara del navegador
// (MediaStreamTrack.applyConstraints). Si el teléfono/navegador no lo permite, se informa el motivo.
import 'dart:js_interop';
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
  function pista() {
    var vs = videos(document, []).filter(function (v) {
      return v.srcObject && v.srcObject.getVideoTracks && v.srcObject.getVideoTracks().some(function (t) { return t.readyState === 'live'; });
    });
    if (!vs.length) return null;
    return vs[vs.length - 1].srcObject.getVideoTracks().filter(function (t) { return t.readyState === 'live'; })[0];
  }
  function caps(t) { try { return t.getCapabilities ? t.getCapabilities() : {}; } catch (e) { return {}; } }
  window.__ldpCam = {
    mejorar: async function () {
      var t = pista(); if (!t) return 'sin camara';
      var c = caps(t); var adv = [];
      if (c.focusMode && c.focusMode.indexOf('continuous') >= 0) adv.push({ focusMode: 'continuous' });
      try { if (adv.length) await t.applyConstraints({ advanced: adv }); } catch (e) {}
      // Más resolución: el lector lee etiquetas desde más lejos (donde el teléfono sí enfoca)
      try {
        if (c.width && c.width.max >= 1280) await t.applyConstraints({ width: { ideal: 1280 }, height: { ideal: 720 } });
      } catch (e) {}
      return 'ok';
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
