import 'package:flutter/material.dart';
import 'db.dart';
import 'util.dart';

/// نافذة تحديث سعر الصرف. ترجع true إذا تم الحفظ
Future<bool> editRateDialog(BuildContext context) async {
  final cur = await DB.rate();
  final ctl = TextEditingController(text: numStr(cur));
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('سعر الصرف'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('1 دولار = كم ليرة سورية؟'),
        const SizedBox(height: 8),
        TextField(controller: ctl, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(border: OutlineInputBorder(), suffixText: 'ل.س')),
        const SizedBox(height: 8),
        const Text('التغيير يؤثر على الفواتير والدفعات الجديدة فقط، أما القديمة فتبقى بسعرها وقت إصدارها.', style: TextStyle(fontSize: 12)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
      ],
    ),
  );
  final v = pnum(ctl.text);
  if (ok == true && v != null && v > 0) {
    await DB.setRate(v);
    return true;
  }
  return false;
}
