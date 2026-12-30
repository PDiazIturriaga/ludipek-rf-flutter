// Claves de usuario (script 168): cambio obligatorio de la clave temporal, "Cambiar mi clave" y
// "¿Olvidó su clave?". Parte de main.dart.
part of '../main.dart';

/// Regla de la clave nueva (la misma que valida el servidor en wms_clave_problema).
String? problemaClaveNueva(String usuario, String clave) {
  if (clave.length < 6) return 'La clave debe tener al menos 6 caracteres.';
  if (clave.length > 30) return 'La clave puede tener como máximo 30 caracteres.';
  if (!RegExp(r'^[A-Za-z0-9ñÑ]+$').hasMatch(clave)) return 'Use solo números y letras (sin espacios ni símbolos).';
  if (RegExp(r'^(.)\1+$').hasMatch(clave)) return 'La clave no puede ser el mismo carácter repetido.';
  if ('01234567890'.contains(clave) || '09876543210'.contains(clave)) return 'La clave no puede ser una secuencia como 123456.';
  if (clave.toUpperCase() == usuario.trim().toUpperCase()) return 'La clave no puede ser igual a su usuario.';
  return null;
}

/// Pide la clave nueva dos veces y la guarda. Devuelve true si quedó cambiada.
/// [claveActual] viene del login (cambio obligatorio); si es null se le pide al usuario.
Future<bool> dialogoCambiarClave(BuildContext context,
    {required String usuario, String? claveActual, bool obligatorio = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: !obligatorio,
    builder: (_) => _DialogoCambioClave(usuario: usuario, claveActual: claveActual, obligatorio: obligatorio),
  );
  return ok == true;
}

class _DialogoCambioClave extends StatefulWidget {
  final String usuario;
  final String? claveActual;
  final bool obligatorio;
  const _DialogoCambioClave({required this.usuario, this.claveActual, this.obligatorio = false});

  @override
  State<_DialogoCambioClave> createState() => _DialogoCambioClaveState();
}

class _DialogoCambioClaveState extends State<_DialogoCambioClave> {
  final TextEditingController _txtActual = TextEditingController();
  final TextEditingController _txtNueva = TextEditingController();
  final TextEditingController _txtRepetir = TextEditingController();
  bool _ver = false;
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _txtActual.dispose();
    _txtNueva.dispose();
    _txtRepetir.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final actual = widget.claveActual ?? _txtActual.text.trim();
    final nueva = _txtNueva.text.trim();
    String? problema;
    if (actual.isEmpty) {
      problema = 'Escriba su clave actual.';
    } else {
      problema = problemaClaveNueva(widget.usuario, nueva);
    }
    if (problema == null && nueva != _txtRepetir.text.trim()) problema = 'Las dos claves nuevas no coinciden.';
    if (problema == null && nueva == actual) problema = 'La clave nueva debe ser distinta de la actual.';
    if (problema != null) {
      setState(() => _error = problema);
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final res = await supabase.rpc('wms_cambiar_mi_clave',
          params: {'p_usuario': widget.usuario, 'p_actual': actual, 'p_nueva': nueva});
      final m = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
      if (!mounted) return;
      if (m['ok'] == true) {
        final avisos = ScaffoldMessenger.of(context);
        Navigator.of(context).pop(true);
        avisos.showSnackBar(const SnackBar(
            content: Text('Clave actualizada. Úsela desde ahora en el celular y en el PC.'),
            backgroundColor: Color(0xFF047857)));
        return;
      }
      setState(() => _error = (m['mensaje'] ?? 'No se pudo cambiar la clave.').toString());
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo cambiar la clave: ${e.toString().replaceAll('WMS: ', '')}');
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  InputDecoration _deco(String etiqueta) => InputDecoration(
        labelText: etiqueta,
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        suffixIcon: IconButton(
          tooltip: _ver ? 'Ocultar' : 'Mostrar',
          icon: Icon(_ver ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          onPressed: () => setState(() => _ver = !_ver),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_guardando,
      child: AlertDialog(
        title: Row(children: [
          const Icon(Icons.key_rounded, color: Color(0xFF1D4ED8)),
          const SizedBox(width: 8),
          Expanded(child: Text(widget.obligatorio ? 'Cree su clave personal' : 'Cambiar mi clave',
              style: const TextStyle(fontWeight: FontWeight.bold))),
        ]),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (widget.obligatorio)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text('Entró con una clave temporal. Para seguir, elija una clave propia que solo usted conozca.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF334155))),
              ),
            if (widget.claveActual == null) ...[
              TextField(controller: _txtActual, obscureText: !_ver, autocorrect: false, enableSuggestions: false,
                  decoration: _deco('Clave actual')),
              const SizedBox(height: 10),
            ],
            TextField(controller: _txtNueva, obscureText: !_ver, autocorrect: false, enableSuggestions: false,
                autofocus: widget.claveActual != null, decoration: _deco('Clave nueva')),
            const SizedBox(height: 10),
            TextField(controller: _txtRepetir, obscureText: !_ver, autocorrect: false, enableSuggestions: false,
                decoration: _deco('Repita la clave nueva'), onSubmitted: (_) => _guardando ? null : _guardar()),
            const SizedBox(height: 8),
            const Text('Mínimo 6 caracteres: números, letras o ambos. No use 123456, 111111 ni su usuario.',
                style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.bold, fontSize: 12.5)),
              ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: _guardando ? null : () => Navigator.of(context).pop(false),
            child: Text(widget.obligatorio ? 'SALIR' : 'CANCELAR'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8), foregroundColor: Colors.white),
            onPressed: _guardando ? null : _guardar,
            child: _guardando
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Text('GUARDAR CLAVE', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}

/// "¿Olvidó su clave?": deja la solicitud en el portal del PC (el supervisor le da una clave temporal).
Future<void> dialogoOlvideClave(BuildContext context, {String usuario = '', String origen = 'RF'}) async {
  final txt = TextEditingController(text: usuario.trim().toUpperCase());
  String? respuesta;
  bool enviando = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: const Row(children: [
          Icon(Icons.help_outline_rounded, color: Color(0xFF1D4ED8)),
          SizedBox(width: 8),
          Expanded(child: Text('¿Olvidó su clave?', style: TextStyle(fontWeight: FontWeight.bold))),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (respuesta == null) ...[
            const Text('Escriba su usuario. Su supervisor verá la solicitud en el PC y le dará una clave temporal.',
                style: TextStyle(fontSize: 13, color: Color(0xFF334155))),
            const SizedBox(height: 12),
            TextField(
              controller: txt,
              autofocus: txt.text.isEmpty,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Usuario / RUT', prefixIcon: Icon(Icons.person)),
            ),
          ] else
            Text(respuesta!, style: const TextStyle(fontSize: 13.5, color: Color(0xFF065F46), fontWeight: FontWeight.w600)),
        ]),
        actions: respuesta != null
            ? [ElevatedButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('ENTENDIDO'))]
            : [
                TextButton(onPressed: enviando ? null : () => Navigator.of(ctx).pop(), child: const Text('CANCELAR')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1D4ED8), foregroundColor: Colors.white),
                  onPressed: enviando
                      ? null
                      : () async {
                          final u = txt.text.trim();
                          if (u.isEmpty) return;
                          setD(() => enviando = true);
                          try {
                            try {
                              await asegurarSesionSupabase();
                            } catch (_) {}
                            final res = await supabase.rpc('wms_solicitar_reseteo_clave',
                                params: {'p_usuario': u, 'p_origen': origen, 'p_bodega': bodegaActiva});
                            final m = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
                            setD(() => respuesta = (m['mensaje'] ?? 'Solicitud enviada.').toString());
                          } catch (e) {
                            setD(() => respuesta = 'No se pudo enviar la solicitud. Avise directamente a su supervisor.');
                          } finally {
                            setD(() => enviando = false);
                          }
                        },
                  child: enviando
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text('PEDIR RESETEO', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
      ),
    ),
  );
  txt.dispose();
}
