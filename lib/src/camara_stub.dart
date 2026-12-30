// Ajustes extra de cámara para el escáner (zoom, linterna, enfoque) cuando la app corre en el NAVEGADOR.
// En Android/iOS nativo no se usa: ahí el zoom y la linterna los maneja mobile_scanner.
import 'dart:typed_data';

bool get esNavegador => false;

Future<void> mejorarCamara() async {}

Future<void> zoomCamara(double fraccion) async =>
    throw UnsupportedError('solo navegador');

Future<void> linternaCamara(bool prender) async =>
    throw UnsupportedError('solo navegador');

bool get detectorNativo => false;

Future<String?> leerNativo(String formatos) async => null;

void detenerNativo() {}

Future<String?> leerFoto(Uint8List bytes, String formatos) async => null;

void interceptarAtras(Future<void> Function()? alVolver) {}

void salirDeLaApp() {}

void avisoTarea() {}

void recargarApp() {}
