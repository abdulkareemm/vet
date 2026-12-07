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

String stockLabel(int pieces, int ipc) {
  if (ipc > 1 && pieces >= 0) return '${pieces ~/ ipc} كرتونة + ${pieces % ipc} قطعة';
  return '$pieces قطعة';
}

String lineLabel(Row_ it) {
  final q = toI(it['qty']), ipc = toI(it['items_per_carton']), p = toI(it['total_pieces']);
  return it['input_unit'] == 'carton' ? '$q كرتونة × $ipc قطعة = $p قطعة' : '$p قطعة';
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

Color balColor(double b) => b > 0 ? Colors.red.shade700 : Colors.green.shade700;
