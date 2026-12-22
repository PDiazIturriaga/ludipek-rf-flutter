// Ficha del producto (script 144): lo que se registra al dar de alta un artículo en la maestra, igual en las dos
// formas de Productos nuevos (escaneo libre y lista de faltantes):
//   nombre y marca (confirmados), condición de almacenamiento, si es de farmacia/veterinario, si controla
//   vencimiento, y peso y medidas de cada empaque (opcional). Se guarda con wms_maestra_completar_ficha.
part of '../main.dart';

class _FichaProducto {
  final nombre = TextEditingController();
  final marca = TextEditingController();
  bool? farmacia;
  bool? vencimiento = true;
  String? temperatura;
  bool sugerido = false;          // farmacia / temperatura propuestos por el nombre o la marca (el operador confirma)
  // empaque (UNIDAD / DISPLAY / CAJA_MASTER) → [peso g, alto cm, ancho cm, largo cm]
  final Map<String, List<TextEditingController>> medidas = {
    for (final e in ['UNIDAD', 'DISPLAY', 'CAJA_MASTER']) e: List.generate(4, (_) => TextEditingController()),
  };

  static const _marcasFarmacia = ['MSD', 'BOEHRINGER', 'ZOETIS', 'ELANCO', 'VIRBAC', 'MERIAL', 'BAYER', 'HOLLIDAY',
      'DRAG PHARMA', 'DRAGPHARMA', 'CENTROVET', 'VETOQUINOL', 'CEVA', 'INTERVET', 'AGROVET'];
  static const _palabrasFrio = ['NOBIVAC', 'VACUNA', 'VACC', 'BIOLOG', 'INSULINA'];

  void limpiar() {
    nombre.clear();
    marca.clear();
    farmacia = null;
    vencimiento = true;
    temperatura = null;
    sugerido = false;
    for (final l in medidas.values) {
      for (final c in l) {
        c.clear();
      }
    }
  }

  /// Llena la ficha: con lo que ya tiene la maestra (wms_maestra_ficha) o, si es nuevo, con NetSuite + una sugerencia.
  void prellenar({String? descripcion, String? marcaTxt, bool? esFarmacia, bool? requiereVenc, String? temp, List? empaques}) {
    limpiar();
    nombre.text = (descripcion ?? '').trim().toUpperCase();
    marca.text = (marcaTxt ?? '').trim().toUpperCase();
    final texto = '${nombre.text} ${marca.text}';
    farmacia = esFarmacia;
    vencimiento = requiereVenc ?? true;
    temperatura = temp;
    if (farmacia == null && _marcasFarmacia.any((m) => marca.text.contains(m) || nombre.text.contains(m))) {
      farmacia = true;
      sugerido = true;
    }
    if (temperatura == null && _palabrasFrio.any((p) => texto.contains(p))) {
      temperatura = 'REFRIGERADO';
      sugerido = true;
    }
    for (final e in (empaques ?? const [])) {
      final m = Map<String, dynamic>.from(e as Map);
      final l = medidas[(m['empaque'] ?? '').toString().toUpperCase() == 'CAJA' ? 'CAJA_MASTER' : (m['empaque'] ?? '').toString().toUpperCase()];
      if (l == null) continue;
      String v(dynamic x) => x == null ? '' : (x is num && x == x.roundToDouble() ? x.toInt().toString() : x.toString());
      l[0].text = v(m['peso_gr']);
      l[1].text = v(m['alto_cm']);
      l[2].text = v(m['ancho_cm']);
      l[3].text = v(m['largo_cm']);
    }
  }

  String? validar() {
    if (nombre.text.trim().length < 5) return 'Escriba el nombre completo del producto (ficha).';
    if (marca.text.trim().isEmpty) return 'Indique la marca del producto (ficha).';
    if (temperatura == null) return 'Indique cómo se almacena: ambiente, refrigerado o congelado (ficha).';
    if (farmacia == null) return 'Indique si es producto de farmacia / veterinario (ficha).';
    for (final e in medidas.entries) {
      for (final c in e.value) {
        final t = c.text.trim().replaceAll(',', '.');
        if (t.isNotEmpty && ((double.tryParse(t) ?? 0) <= 0)) return 'Revise peso y medidas: deben ser números mayores que cero.';
      }
    }
    return null;
  }

  /// Parámetros de wms_maestra_completar_ficha. [empaques] = (empaque, unidades) que existen para el SKU.
  Map<String, dynamic> parametros(String sku, String usuario, List<MapEntry<String, int>> empaques) {
    double? n(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));
    return {
      'p_sku': sku,
      'p_descripcion': nombre.text.trim(),
      'p_marca': marca.text.trim(),
      'p_es_farmacia': farmacia,
      'p_requiere_vencimiento': vencimiento ?? true,
      'p_temperatura': temperatura,
      'p_empaques': [
        for (final e in empaques)
          if (medidas[e.key] != null && medidas[e.key]!.any((c) => c.text.trim().isNotEmpty))
            {
              'empaque': e.key,
              'unidades': e.value,
              'peso_gr': n(medidas[e.key]![0]),
              'alto_cm': n(medidas[e.key]![1]),
              'ancho_cm': n(medidas[e.key]![2]),
              'largo_cm': n(medidas[e.key]![3]),
            }
      ],
      'p_usuario': usuario,
    };
  }

  void dispose() {
    nombre.dispose();
    marca.dispose();
    for (final l in medidas.values) {
      for (final c in l) {
        c.dispose();
      }
    }
  }

  /// La sección en pantalla. [empaques] = (empaque, título) para peso y medidas; [alCambiar] = setState del padre.
  Widget seccion({required VoidCallback alCambiar, required List<MapEntry<String, String>> empaques}) {
    const morado = Color(0xFF7C3AED);
    InputDecoration deco(String l, {String? hint}) => InputDecoration(
        labelText: l, hintText: hint, isDense: true, filled: true, fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)));
    Widget chipTemp(String valor, String texto, IconData icono) => ChoiceChip(
          avatar: Icon(icono, size: 16, color: temperatura == valor ? Colors.white : const Color(0xFF475569)),
          label: Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
              color: temperatura == valor ? Colors.white : const Color(0xFF334155))),
          selected: temperatura == valor,
          selectedColor: morado,
          showCheckmark: false,
          onSelected: (_) {
            temperatura = valor;
            alCambiar();
          },
        );
    Widget siNo(String titulo, String ayuda, bool? valor, ValueChanged<bool> cambiar) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titulo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                Text(ayuda, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
              ]),
            ),
            for (final op in const [true, false]) ...[
              const SizedBox(width: 6),
              ChoiceChip(
                label: Text(op ? 'Sí' : 'No', style: TextStyle(fontWeight: FontWeight.w800,
                    color: valor == op ? Colors.white : const Color(0xFF334155))),
                selected: valor == op,
                selectedColor: morado,
                showCheckmark: false,
                onSelected: (_) {
                  cambiar(op);
                  alCambiar();
                },
              ),
            ],
          ]),
        );
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFDDD6FE))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.badge_rounded, color: morado, size: 20),
          SizedBox(width: 6),
          Text('FICHA DEL PRODUCTO', style: TextStyle(fontWeight: FontWeight.w900, color: morado)),
        ]),
        const Text('Revise y complete: así queda el producto en el WMS.', style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
        const SizedBox(height: 10),
        TextField(controller: nombre, textCapitalization: TextCapitalization.characters,
            inputFormatters: [UpperCaseTextFormatter()], decoration: deco('Nombre del producto *', hint: 'Como figura en el empaque')),
        const SizedBox(height: 8),
        TextField(controller: marca, textCapitalization: TextCapitalization.characters,
            inputFormatters: [UpperCaseTextFormatter()], decoration: deco('Marca *')),
        const SizedBox(height: 12),
        const Text('Almacenamiento *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, children: [
          chipTemp('AMBIENTE', 'Ambiente', Icons.wb_sunny_outlined),
          chipTemp('REFRIGERADO', 'Refrigerado 2–8 °C', Icons.kitchen_rounded),
          chipTemp('CONGELADO', 'Congelado', Icons.ac_unit_rounded),
        ]),
        siNo('Farmacia / veterinario *', 'Se pickea en el equipo de farmacia', farmacia, (v) => farmacia = v),
        siNo('Controla lote y vencimiento', 'Se pide lote y fecha al recibir, contar y pickear', vencimiento, (v) => vencimiento = v),
        if (sugerido)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Sugerido por el nombre o la marca: confírmelo.',
                style: TextStyle(fontSize: 11, color: Color(0xFFB45309), fontWeight: FontWeight.w700)),
          ),
        Theme(
          data: ThemeData(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Peso y medidas (opcional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            subtitle: const Text('Para ubicación, cubicaje y despacho', style: TextStyle(fontSize: 11)),
            children: [
              for (final e in empaques)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Row(children: [
                      for (var i = 0; i < 4; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: medidas[e.key]![i],
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: deco(const ['Peso g', 'Alto cm', 'Ancho cm', 'Largo cm'][i]),
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ]),
                  ]),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}
