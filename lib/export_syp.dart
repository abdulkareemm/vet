import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'db.dart';
import 'pdf_service.dart';
import 'util.dart';

/// يسأل عن سعر الصرف (1 دولار = كم ليرة) ثم عن الإجراء. يرجع (السعر، طباعة؟) أو null عند الإلغاء
Future<(double, bool)?> askSypExport(BuildContext context) async {
  final s = await DB.settings();
  final init = double.tryParse(s['export_rate'] ?? '') ?? await DB.rate();
  final ctl = TextEditingController(text: init > 1 ? numStr(init) : '');
  if (!context.mounted) return null;
  final r = await showDialog<(double, bool)>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final v = pnum(ctl.text);
      final ok = v != null && v > 0;
      return AlertDialog(
        title: const Text('إخراج بالليرة السورية'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('سعر الصرف: 1 دولار = كم ليرة؟'),
          const SizedBox(height: 8),
          TextField(
            controller: ctl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(border: OutlineInputBorder(), suffixText: 'ل.س'),
            onChanged: (_) => set(() {}),
          ),
          const SizedBox(height: 8),
          const Text('تظهر الأسعار والإجمالي والرصيد بالليرة حسب هذا السعر. الفاتورة وحساب الزبون يبقيان بالدولار ولا يتغيران.', style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton.tonal(onPressed: ok ? () => Navigator.pop<(double, bool)>(ctx, (v!, false)) : null, child: const Text('مشاركة / حفظ')),
          FilledButton(onPressed: ok ? () => Navigator.pop<(double, bool)>(ctx, (v!, true)) : null, child: const Text('طباعة')),
        ],
      );
    }),
  );
  if (r != null) await DB.setSetting('export_rate', r.$1.toString());
  return r;
}

Future<void> exportSyp(BuildContext context, Future<Uint8List> Function(double rate) build, String name) async {
  final r = await askSypExport(context);
  if (r == null || !context.mounted) return;
  await PdfService.run(context, () => build(r.$1), name, print: r.$2);
}
