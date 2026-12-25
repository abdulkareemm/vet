import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'db.dart';
import 'util.dart';

class PdfService {
  static Future<pw.ThemeData> _theme() async {
    try {
      final r = pw.Font.ttf(await rootBundle.load('assets/fonts/Amiri-Regular.ttf'));
      final b = pw.Font.ttf(await rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
      return pw.ThemeData.withFont(base: r, bold: b);
    } catch (_) {
      // احتياطي: تحميل الخط من الإنترنت (يحتاج اتصالاً أول مرة فقط)
      return pw.ThemeData.withFont(
          base: await PdfGoogleFonts.amiriRegular(), bold: await PdfGoogleFonts.amiriBold());
    }
  }

  /// الرصيد بالكلمات (عليه / له) لتفادي مشاكل علامة السالب في الاتجاه RTL
  static String _bal(double v, String cur) {
    if (v < -0.0001) return 'عليه ${moneyC(-v, cur)}';
    if (v > 0.0001) return 'له ${moneyC(v, cur)}';
    return moneyC(0, cur);
  }

  static pw.Widget _t(String s, {double size = 10, bool bold = false, pw.TextAlign align = pw.TextAlign.right}) =>
      pw.Text(s,
          textDirection: pw.TextDirection.rtl,
          textAlign: align,
          style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal));

  static pw.Widget _row(List<String> cells, List<int> flex, {bool head = false, int nameCol = 1}) => pw.Container(
        decoration: pw.BoxDecoration(
            color: head ? PdfColors.grey300 : null,
            border: const pw.Border(bottom: pw.BorderSide(width: .5, color: PdfColors.grey500))),
        padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 3),
        child: pw.Row(children: [
          for (var i = 0; i < cells.length; i++)
            pw.Expanded(
                flex: flex[i],
                child: _t(cells[i],
                    bold: head, size: 9.5, align: i == nameCol ? pw.TextAlign.right : pw.TextAlign.center)),
        ]),
      );

  static pw.Widget _kv(String k, String v, {bool bold = false, double size = 11}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        _t(k, bold: bold, size: size),
        _t(v, bold: bold, size: size, align: pw.TextAlign.left),
      ]));

  static List<pw.Widget> _header(Map<String, String> shop, String title) => [
        pw.Center(child: _t(shop['shop_name']?.isNotEmpty == true ? shop['shop_name']! : 'مستودع المستلزمات البيطرية', size: 20, bold: true, align: pw.TextAlign.center)),
        if ((shop['shop_phone'] ?? '').isNotEmpty) pw.Center(child: _t('هاتف: ${shop['shop_phone']}', align: pw.TextAlign.center)),
        if ((shop['shop_address'] ?? '').isNotEmpty) pw.Center(child: _t(shop['shop_address']!, align: pw.TextAlign.center)),
        pw.Divider(),
        pw.Center(child: _t(title, size: 16, bold: true, align: pw.TextAlign.center)),
        pw.SizedBox(height: 8),
      ];

  static Future<List<pw.Widget>> _invoiceWidgets(int id, Map<String, String> shop) async {
    final data = await DB.invoiceFull(id);
    final inv = data['invoice'] as Row_;
    final cust = data['customer'] as Row_;
    final items = (data['items'] as List).cast<Row_>();
    final st = await DB.statement(toI(cust['id']));
    final row = st.firstWhere((r) => r['type'] == 'invoice' && r['ref'] == inv['id']);
    final after = dbl(row['balance']);
    final before = after + dbl(row['debit']);
    final cur = str(inv['currency']);
    final acct = str(cust['currency']);
    const flex = [1, 4, 5, 3, 3];
    var n = 0;
    return [
      ..._header(shop, 'فاتورة رقم ${inv['number']}'),
      _kv('التاريخ', fmtDate(inv['date'])),
      _kv('الزبون', str(cust['name'])),
      if (str(cust['phone']).isNotEmpty) _kv('الهاتف', str(cust['phone'])),
      pw.SizedBox(height: 8),
      _row(['#', 'المادة', 'الكمية', 'السعر', 'الإجمالي'], flex, head: true),
      for (final it in items)
        _row([
          '${++n}',
          str(it['product_name']),
          lineLabel(it),
          '${moneyC(it['unit_price'], cur)}${it['input_unit'] == 'carton' ? ' /${str(it['pack_unit']).isEmpty ? 'كرتونة' : str(it['pack_unit'])}' : ' /قطعة'}',
          moneyC(it['line_total'], cur)
        ], flex),
      pw.SizedBox(height: 10),
      _kv('إجمالي الفاتورة', moneyC(inv['total'], cur), bold: true, size: 13),
      if (cur == 'USD' && cur != acct) _kv('سعر الصرف', '1\$ = ${money(inv['rate'])} ل.س'),
      if (cur == 'USD' && cur != acct) _kv('يُخصم من حساب الزبون', moneyC(row['debit'], acct)),
      pw.Divider(),
      _kv('الرصيد السابق', _bal(before, acct)),
      _kv('الرصيد بعد الفاتورة', _bal(after, acct), bold: true),
      if (str(inv['note']).isNotEmpty) ...[pw.SizedBox(height: 6), _t('ملاحظات: ${inv['note']}')],
      if ((shop['footer'] ?? '').isNotEmpty) ...[pw.SizedBox(height: 14), pw.Center(child: _t(shop['footer']!, align: pw.TextAlign.center))],
    ];
  }

  /// فاتورة واحدة أو عدة فواتير مدمجة في ملف PDF واحد
  static Future<Uint8List> invoices(List<int> ids) async {
    final shop = await DB.settings();
    final doc = pw.Document(theme: await _theme());
    final list = await DB.invoices(ids: ids);
    final sorted = list.map((e) => toI(e['id'])).toList();
    if (sorted.length > 1) {
      var n = 0;
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        build: (_) {
          final totals = <String, double>{};
          for (final e in list) {
            totals[str(e['currency'])] = (totals[str(e['currency'])] ?? 0) + dbl(e['total']);
          }
          return [
            ..._header(shop, 'ملخص الفواتير'),
            _row(['#', 'الزبون', 'رقم الفاتورة', 'التاريخ', 'المبلغ'], [1, 4, 3, 4, 3], head: true),
            for (final e in list)
              _row(['${++n}', str(e['customer_name']), '${e['number']}', fmtDate(e['date']), moneyC(e['total'], e['currency'])], [1, 4, 3, 4, 3]),
            pw.SizedBox(height: 10),
            _kv('عدد الفواتير', '${list.length}'),
            for (final k in totals.keys) _kv('المجموع (${curName(k)})', moneyC(totals[k], k), bold: true, size: 13),
          ];
        },
      ));
    }
    for (final id in sorted) {
      final w = await _invoiceWidgets(id, shop);
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => w,
      ));
    }
    return doc.save();
  }

  static Future<Uint8List> statement(int cid) async {
    final shop = await DB.settings();
    final c = await DB.customer(cid);
    final st = await DB.statement(cid);
    final doc = pw.Document(theme: await _theme());
    const flex = [3, 5, 2, 2, 3];
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => [
        ..._header(shop, 'كشف حساب'),
        _kv('الزبون', str(c['name'])),
        _kv('الرصيد الحالي', _bal(dbl(c['balance']), str(c['currency'])), bold: true, size: 13),
        pw.SizedBox(height: 8),
        _row(['التاريخ', 'البيان', 'فواتير', 'دفعات', 'الرصيد'], flex, head: true),
        for (final r in st)
          _row([
            r['date'] == '' ? '' : fmtDate(r['date']),
            str(r['desc']) + (str(r['orig']).isEmpty ? '' : ' [${r['orig']}]'),
            dbl(r['debit']) == 0 ? '' : money(r['debit']),
            dbl(r['credit']) == 0 ? '' : money(r['credit']),
            _bal(dbl(r['balance']), str(c['currency']))
          ], flex, nameCol: 1),
      ],
    ));
    return doc.save();
  }

  static Future<void> run(BuildContext context, Future<Uint8List> Function() build, String name,
      {required bool print}) async {
    try {
      final bytes = await build();
      if (print) {
        await Printing.layoutPdf(onLayout: (_) async => bytes, name: name);
      } else {
        await Printing.sharePdf(bytes: bytes, filename: '$name.pdf');
      }
    } catch (e) {
      if (context.mounted) toast(context, 'تعذر إنشاء الملف: $e');
    }
  }
}
