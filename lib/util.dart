import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

const kCats = ['طعام قطط', 'طعام كلاب', 'رمل', 'بيطري', 'إكسسوارات', 'أخرى'];
const kMethods = ['نقدي', 'حوالة', 'شيك', 'أخرى'];

typedef Row_ = Map<String, Object?>;

double dbl(Object? v) => ((v as num?) ?? 0).toDouble();
int toI(Object? v) => ((v as num?) ?? 0).toInt();
String str(Object? v) => (v ?? '').toString();

final _nf = NumberFormat('#,##0.##');
String money(Object? v) => _nf.format(dbl(v));
String numStr(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

String fmtDate(Object? v) {
  try {
    return DateFormat('yyyy/MM/dd HH:mm').format(DateTime.parse(v.toString()));
  } catch (_) {
    return '';
  }
}

/// يقبل الأرقام العربية والهندية ويحوّلها لأرقام لاتينية
double? pnum(String s) {
  final b = StringBuffer();
  for (final c in s.trim().codeUnits) {
    if (c >= 0x0660 && c <= 0x0669) {
      b.writeCharCode(c - 0x0660 + 48);
    } else if (c >= 0x06F0 && c <= 0x06F9) {
      b.writeCharCode(c - 0x06F0 + 48);
    } else if (c == 0x066B || c == 0x060C || c == 0x002C) {
      b.write(c == 0x002C ? '' : '.');
    } else {
      b.writeCharCode(c);
    }
  }
  return double.tryParse(b.toString());
}

const kPacks = ['كرتونة', 'علبة', 'طرد', 'باكيت', 'كيس', 'شوال'];

String stockLabel(int pieces, int ipc, [Object? pack]) {
  final pk = str(pack).isEmpty ? 'كرتونة' : str(pack);
  if (ipc > 1 && pieces >= 0) return '${pieces ~/ ipc} $pk + ${pieces % ipc} قطعة';
  return '$pieces قطعة';
}

String lineLabel(Row_ it) {
  final q = toI(it['qty']), ipc = toI(it['items_per_carton']), p = toI(it['total_pieces']);
  final pk = str(it['pack_unit']).isEmpty ? 'كرتونة' : str(it['pack_unit']);
  return it['input_unit'] == 'carton' ? '$q $pk × $ipc قطعة = $p قطعة' : '$p قطعة';
}

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<bool> confirm(BuildContext c, String msg) async {
  final r = await showDialog<bool>(
    context: c,
    builder: (ctx) => AlertDialog(
      content: Text(msg),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تأكيد')),
      ],
    ),
  );
  return r ?? false;
}

/// رصيد الزبون: السالب = عليه دين (أحمر)، الموجب = له (أخضر)
Color balColor(double b) => b < 0 ? Colors.red.shade700 : Colors.green.shade700;

/// عرض الرصيد مع الإشارة (السالب يظهر دائماً بعلامة - على اليسار)
String moneyS(Object? v, Object? cur) {
  final d = dbl(v);
  final s = moneyC(d.abs(), cur);
  return d < 0 ? '\u2066-$s\u2069' : s;
}

// ---------------- العملات ----------------
// سعر الصرف دائماً = كم ليرة سورية مقابل 1 دولار
const kCurs = ['USD', 'SYP'];
String curSym(Object? c) => c == 'SYP' ? 'ل.س' : r'$';
String curName(String c) => c == 'SYP' ? 'ليرة سورية' : 'دولار';
String moneyC(Object? v, Object? cur) => '${money(v)} ${curSym(cur)}';

double conv(double a, String from, String to, double rate) {
  if (from == to || rate <= 0) return a;
  return from == 'USD' ? a * rate : a / rate;
}

double rnd(double v, String cur) => cur == 'SYP' ? v.roundToDouble() : (v * 100).roundToDouble() / 100;

String numStr0(double v) => v == 0 ? '' : numStr(v);
String? optNum(String? v) => (v == null || v.trim().isEmpty) ? null : (pnum(v) == null ? 'أدخل رقماً صحيحاً' : null);

/// رقم الفاتورة بصيغة 0005
String invNo(Object? n) => toI(n).toString().padLeft(4, '0');

/// اسم ملف آمن (يزيل الرموز غير المسموحة ويبدّل المسافات بشرطة سفلية)
String safeName(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '').trim().replaceAll(RegExp(r'\s+'), '_');
