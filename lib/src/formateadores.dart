// Formateadores de texto, fechas y códigos GS1.
// Parte de main.dart (se movió tal cual desde main.dart).
part of '../main.dart';

// =====================================================================
// 2. FORMATEADORES AUTOMÁTICOS
// =====================================================================

class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    return TextEditingValue(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
    );
  }
}

/// Perú Céntrica (scripts 148 y 149): estante E1 (E1-01-01), refrigeradoras (R-01-01) y piso P1 (P1-01) son picking en todos sus niveles.
/// (EA-01-01 era el nombre anterior del estante; se deja por compatibilidad.)
bool esUbicacionPickingPeru(String codigo) =>
    RegExp(r'^(E1-\d{2}-\d{2}|EA-\d{2}-\d{2}|R-\d{2}-\d{2}|P1-\d{2})$').hasMatch(codigo.trim().toUpperCase());

/// Ubicación de rack al digitar: pone solo los guiones ("A" → "A-", "A01" → "A-01-", "A0102" → "A-01-02").
/// Otros códigos (ESTANTE-GIWI, ANDEN, MERMA…) quedan tal cual se escriben, en mayúsculas.
class UbicacionRackInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    String t = newValue.text.toUpperCase();
    final creciendo = t.length > oldValue.text.length;
    // Letra + letra: no es rack (ej. "ES" de ESTANTE): se quita el guion que se puso después de la primera letra
    if (RegExp(r'^[A-Z]-[A-Z]').hasMatch(t)) t = t[0] + t.substring(2);
    // Pisos de Perú (P1 … P5, script 148): "P1" → "P1-", "P101" → "P1-01" (no es un rack P)
    final mp = RegExp(r'^P-?([1-9])-?(\d{0,2})$').firstMatch(t);
    if (mp != null) {
      final d = mp.group(2)!;
      t = 'P${mp.group(1)}${d.isNotEmpty || creciendo ? '-' : ''}$d';
      return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    }
    // Estante E1 de Perú (script 149): "E1-0102" → "E1-01-02". Se reconoce porque después del 1 viene un guion
    // (un rack siempre lleva 2 dígitos de columna, nunca uno solo seguido de guion): "E-1-" → "E1-".
    if (RegExp(r'^E-1-$').hasMatch(t)) t = 'E1-';
    final me = RegExp(r'^E1-([\d-]*)$').firstMatch(t);
    if (me != null) {
      final d = me.group(1)!.replaceAll('-', '');
      if (d.length <= 4) {
        final b = StringBuffer('E1-');
        b.write(d.length > 2 ? d.substring(0, 2) : d);
        if (d.length > 2 || (d.length == 2 && creciendo)) b.write('-');
        if (d.length > 2) b.write(d.substring(2));
        t = b.toString();
      }
      return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    }
    final m = RegExp(r'^([A-Z])([\d-]*)$').firstMatch(t);
    if (m != null) {
      final d = m.group(2)!.replaceAll('-', '');
      if (d.length <= 4) {
        final b = StringBuffer(m.group(1)!);
        if (d.isNotEmpty || creciendo) b.write('-');
        b.write(d.length > 2 ? d.substring(0, 2) : d);
        if (d.length > 2 || (d.length == 2 && creciendo)) b.write('-');
        if (d.length > 2) b.write(d.substring(2));
        t = b.toString();
      }
    }
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

class FechaInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    String digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 8) digits = digits.substring(0, 8);

    final buffer = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      buffer.write(digits[i]);
      if ((i == 1 || i == 3) && i != digits.length - 1) {
        buffer.write('/');
      }
    }
    final formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

class UbicacionInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    // Permite borrar limpiamente sin forzar la reaparición del guion
    if (oldValue.text.length > newValue.text.length) {
      return TextEditingValue(
        text: newValue.text.toUpperCase(),
        selection: newValue.selection,
      );
    }

    String text = newValue.text.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    // Códigos con 2 letras (arena MK/BE/ME, Temuco AL-01-14, EI-02-04): guion tras las letras y cada 2 dígitos.
    final dosLetras = RegExp(r'^([A-Z]{2})(\d+)$').firstMatch(text);
    if (dosLetras != null) {
      final dig = dosLetras.group(2)!;
      final partes = <String>[dosLetras.group(1)!];
      for (var i = 0; i < dig.length && partes.length < 3; i += 2) {
        partes.add(i + 2 <= dig.length ? dig.substring(i, i + 2) : dig.substring(i));
      }
      final f = partes.join('-');
      return TextEditingValue(text: f, selection: TextSelection.collapsed(offset: f.length));
    }
    if (RegExp(r'^[A-Z]{2}').hasMatch(text)) {
      // Letras sin números todavía (o ZONA-…, ESTANTE-GIWI): se deja como lo escribe
      final t = newValue.text.toUpperCase();
      return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    }
    final buffer = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      buffer.write(text[i]);
      // Inserta guion tras la zona (posición 0) y el pasillo (posición 2)
      if (i == 0 || i == 2) {
        buffer.write('-');
      }
    }

    String formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

String? normalizarFechaSql(String? fechaTexto) {
  final texto = (fechaTexto ?? '').trim();
  if (texto.isEmpty) return null;

  final formatos = [
    DateFormat('yyyy-MM-dd'),
    DateFormat('dd.MM.yyyy'),
    DateFormat('dd-MM-yyyy'),
    DateFormat('dd/MM/yyyy'),
    DateFormat('MM.dd.yyyy'),
    DateFormat('MM/dd/yyyy'),
    DateFormat('MM-dd-yyyy'),
  ];

  for (final fmt in formatos) {
    try {
      final dt = fmt.parseStrict(texto);
      // Supabase (o el trigger) exige explícitamente DD-MM-YYYY con guiones
      return DateFormat('dd-MM-yyyy').format(dt);
    } catch (_) {}
  }

  if (RegExp(r'^\d{6}$').hasMatch(texto)) {
    final yy = texto.substring(0, 2);
    final mm = texto.substring(2, 4);
    var dd = texto.substring(4, 6);
    if (dd == '00') dd = '28';
    return '$dd-$mm-20$yy';
  }
  
  // Si no hizo match con nada, forzamos guiones
  return texto.replaceAll('/', '-').replaceAll('.', '-');
}

/// Códigos GS1 (GS1-128, DataMatrix y QR GS1 de farmacia/veterinaria) con o sin paréntesis:
///   "(01)08713184331908(17)281000(10)A874F01"  o  "]d20108713184331908172810001 0A874F01" (con separador GS)
/// Devuelve: gtin (14 dígitos), vencimiento (DD/MM/AAAA; día "00" = último día del mes), lote, serie, sscc,
/// cajas (AI 37), oc (AI 400). Un EAN-13 / DUN-14 suelto NO es GS1: devuelve {}.
Map<String, dynamic> parsearCodigoGs1128(String cadenaCruda) {
  // El lector puede anteponer el FNC1 / GS (se ve como "▯") u otro carácter de control: se quita todo lo que no sea
  // letra, número, "(" o "]" al inicio; los GS de en medio se mantienen (separan lote / serie)
  var s = cadenaCruda.replaceFirst(RegExp(r'^[^0-9A-Za-z(\]]+'), '').trim().replaceFirst(RegExp(r'^\][A-Za-z]\d'), '');
  s = s.replaceFirst(RegExp(r'^[^0-9A-Za-z(]+'), '');
  final Map<String, dynamic> resultado = {};
  if (s.isEmpty) return resultado;

  String fecha(String v) {
    final yy = int.tryParse(v.substring(0, 2)) ?? 0, mm = int.tryParse(v.substring(2, 4)) ?? 1;
    var dd = int.tryParse(v.substring(4, 6)) ?? 0;
    final anio = 2000 + yy;
    if (dd == 0 && mm >= 1 && mm <= 12) dd = DateTime(anio, mm + 1, 0).day;   // "00" = fin de mes
    return '${dd.toString().padLeft(2, '0')}/${mm.toString().padLeft(2, '0')}/$anio';
  }

  void guardar(String ai, String val) {
    if (ai == '00' && val.length >= 18) {
      resultado['sscc'] = val.substring(0, 18);
    } else if ((ai == '01' || ai == '02') && val.length >= 14) {
      resultado['gtin'] = val.substring(0, 14);
    } else if (ai == '37') {
      final mCant = RegExp(r'^(\d+)').firstMatch(val);
      if (mCant != null) resultado['cajas'] = int.parse(mCant.group(1)!);
    } else if (ai == '17' && val.length >= 6) {
      resultado['vencimiento'] = fecha(val);
    } else if (ai == '15' && val.length >= 6) {
      resultado['vencimiento'] ??= fecha(val);           // "consumir preferentemente antes de"
    } else if (ai == '11' && val.length >= 6) {
      resultado['fabricacion'] = fecha(val);
    } else if (ai == '10') {
      resultado['lote'] = val.toUpperCase();
    } else if (ai == '21') {
      resultado['serie'] = val.toUpperCase();
    } else if (ai == '400') {
      resultado['oc'] = val.toUpperCase();
    }
  }

  // 1) Con paréntesis (lo que imprime la etiqueta o devuelven algunos lectores)
  if (s.contains('(') && s.contains(')')) {
    final exp = RegExp(r'\((\d{2,4})\)(.*?)(?=\(\d{2,4}\)|$)');
    for (final match in exp.allMatches(s)) {
      guardar(match.group(1)!, match.group(2)!.replaceAll('\x1d', '').trim());
    }
    return resultado;
  }

  // 2) Cadena cruda: debe empezar con SSCC (00) o GTIN (01/02) y traer algo más que el GTIN solo
  if (!RegExp(r'^(00\d{18}|0[12]\d{14}.)').hasMatch(s)) return resultado;
  const fijos = {'00': 18, '01': 14, '02': 14, '11': 6, '12': 6, '13': 6, '15': 6, '16': 6, '17': 6, '20': 2};
  const variables3 = {'400', '240', '241'};
  const variables2 = {'10', '21', '22', '30', '37'};
  var r = s;
  while (r.isNotEmpty) {
    r = r.replaceFirst(RegExp(r'^[\x1d\s]+'), '');
    if (r.length < 3) break;
    final ai3 = r.substring(0, 3), ai2 = r.substring(0, 2);
    // Etiqueta de pallet de siempre: cantidad (37) seguida de la OC (400) sin separador
    final m37400 = RegExp(r'^37(\d{1,4})400([A-Za-z0-9\-_]+)$').firstMatch(r);
    if (m37400 != null) {
      resultado['cajas'] = int.parse(m37400.group(1)!);
      resultado['oc'] = m37400.group(2)!.toUpperCase();
      break;
    }
    if (variables3.contains(ai3)) {
      final fin = r.indexOf('\x1d', 3);
      guardar(ai3, fin < 0 ? r.substring(3) : r.substring(3, fin));
      r = fin < 0 ? '' : r.substring(fin + 1);
    } else if (fijos.containsKey(ai2)) {
      final n = fijos[ai2]!;
      if (r.length < 2 + n) break;
      guardar(ai2, r.substring(2, 2 + n));
      r = r.substring(2 + n);
    } else if (variables2.contains(ai2)) {
      final fin = r.indexOf('\x1d', 2);
      guardar(ai2, fin < 0 ? r.substring(2) : r.substring(2, fin));
      r = fin < 0 ? '' : r.substring(fin + 1);
    } else {
      break;
    }
  }
  return resultado;
}

/// Lo que se escaneó, listo para buscar el producto en la maestra:
///   · código GS1 (QR / DataMatrix / GS1-128) → el GTIN (sin el 0 de relleno: 08713184331908 → 8713184331908),
///     más su lote y vencimiento (DD/MM/AAAA) para completarlos solos
///   · cualquier otro código (EAN, SKU, LPN) → tal cual
Map<String, String> leerCodigoProducto(String raw) {
  final limpio = raw.replaceAll(RegExp(r'^[^0-9A-Za-z(\]\-]+'), '').trim();
  final g = parsearCodigoGs1128(limpio);
  final gtin = (g['gtin'] ?? '').toString();
  if (gtin.length == 14) {
    final codigo = gtin.startsWith('0') ? gtin.substring(1) : gtin;
    return {
      'codigo': codigo,
      'gtin': gtin,
      'lote': (g['lote'] ?? '').toString(),
      'vencimiento': (g['vencimiento'] ?? '').toString(),
      'gs1': 'SI',
    };
  }
  return {'codigo': limpio.toUpperCase(), 'gtin': '', 'lote': '', 'vencimiento': '', 'gs1': ''};
}

/// Variantes de un código numérico para compararlo con la maestra (con o sin ceros a la izquierda, 13 o 14 dígitos).
Set<String> variantesCodigo(String codigo) {
  final c = codigo.trim().toUpperCase();
  final out = <String>{c};
  if (RegExp(r'^\d+$').hasMatch(c)) {
    final sin = c.replaceFirst(RegExp(r'^0+'), '');
    if (sin.isNotEmpty) out..add(sin)..add(sin.padLeft(13, '0'))..add(sin.padLeft(14, '0'));
  }
  return out;
}
