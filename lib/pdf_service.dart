import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'db.dart';
import 'util.dart';

class PdfService {
  // خطوط PDF المتاحة (الملفات تُحمَّل أثناء البناء إلى assets/fonts، وإن غاب أحدها يُستعمل أميري)
  static const fontFiles = <String, (String, String)>{
    'amiri': ('Amiri-Regular.ttf', 'Amiri-Bold.ttf'),
    'tajawal': ('Tajawal-Regular.ttf', 'Tajawal-Bold.ttf'),
    'almarai': ('Almarai-Regular.ttf', 'Almarai-Bold.ttf'),
  };

  static PdfColor _accent = PdfColor.fromInt(0xFF009688);
  static PdfColor _tint = PdfColors.grey100;

  static void _style(Map<String, String> shop) {
    final v = int.tryParse(shop['pdf_color'] ?? '') ?? 0xFF009688;
    _accent = PdfColor.fromInt(v);
    PdfColor mix(double k) => PdfColor(_accent.red + (1 - _accent.red) * k, _accent.green + (1 - _accent.green) * k, _accent.blue + (1 - _accent.blue) * k);
    _tint = mix(.9);
  }

  static Future<pw.ThemeData> _theme(String key) async {
    for (final k in <String>[key, 'amiri']) {
      final f = fontFiles[k];
      if (f == null) continue;
      try {
        final r = pw.Font.ttf(await rootBundle.load('assets/fonts/${f.$1}'));
        final b = pw.Font.ttf(await rootBundle.load('assets/fonts/${f.$2}'));
        return pw.ThemeData.withFont(base: r, bold: b);
      } catch (_) {}
    }
    // احتياطي: تحميل الخط من الإنترنت (يحتاج اتصالاً أول مرة فقط)
    return pw.ThemeData.withFont(base: await PdfGoogleFonts.amiriRegular(), bold: await PdfGoogleFonts.amiriBold());
  }

  /// الرصيد بالكلمات (عليه / له) لتفادي مشاكل علامة السالب في الاتجاه RTL
  static String _bal(double v, String cur) {
    if (v < -0.0001) return 'عليه ${moneyC(-v, cur)}';
    if (v > 0.0001) return 'له ${moneyC(v, cur)}';
    return moneyC(0, cur);
  }

  static PdfColor _balColor(double v) => v < -0.0001 ? PdfColors.red800 : PdfColors.green800;

  static pw.Widget _t(String s, {double size = 10, bool bold = false, pw.TextAlign align = pw.TextAlign.right, PdfColor? color}) =>
      pw.Text(s,
          textDirection: pw.TextDirection.rtl,
          textAlign: align,
          style: pw.TextStyle(fontSize: size, color: color, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal));

  static pw.Widget _row(List<String> cells, List<int> flex, {bool head = false, int nameCol = 1, bool zebra = false}) => pw.Container(
        decoration: pw.BoxDecoration(
          color: head ? _accent : (zebra ? _tint : null),
          border: head ? null : const pw.Border(bottom: pw.BorderSide(width: .4, color: PdfColors.grey400)),
        ),
        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4),
        child: pw.Row(children: [
          for (var i = 0; i < cells.length; i++)
            pw.Expanded(
                flex: flex[i],
                child: _t(cells[i], bold: head, size: 9.5, color: head ? PdfColors.white : null, align: i == nameCol ? pw.TextAlign.right : pw.TextAlign.center)),
        ]),
      );

  static pw.Widget _kv(String k, String v, {bool bold = false, double size = 11, PdfColor? color}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        _t(k, bold: bold, size: size),
        _t(v, bold: bold, size: size, color: color, align: pw.TextAlign.left),
      ]));

  /// صندوق ملوّن فاتح يحوي أسطراً (معلومات الزبون والتاريخ...)
  static pw.Widget _box(List<pw.Widget> children, {bool outline = false}) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: pw.BoxDecoration(
          color: outline ? null : _tint,
          border: outline ? pw.Border.all(color: _accent, width: 1.2) : null,
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
        ),
        child: pw.Column(children: children),
      );

  static List<pw.Widget> _header(Map<String, String> shop, String? title) => [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: pw.BoxDecoration(color: _accent, borderRadius: pw.BorderRadius.all(pw.Radius.circular(10))),
          child: pw.Column(children: [
            _t(shop['shop_name']?.isNotEmpty == true ? shop['shop_name']! : 'مستودع المستلزمات البيطرية', size: 21, bold: true, color: PdfColors.white, align: pw.TextAlign.center),
            if ((shop['shop_phone'] ?? '').isNotEmpty) _t('هاتف: ${shop['shop_phone']}', color: PdfColors.white, align: pw.TextAlign.center),
            if ((shop['shop_address'] ?? '').isNotEmpty) _t(shop['shop_address']!, color: PdfColors.white, align: pw.TextAlign.center),
          ]),
        ),
        pw.SizedBox(height: 12),
        if (title != null) ...[
          pw.Center(child: _t(title, size: 17, bold: true, color: _accent, align: pw.TextAlign.center)),
          pw.SizedBox(height: 8),
        ],
      ];

  static pw.Widget _footer(pw.Context c) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Column(children: [
          pw.Divider(color: PdfColors.grey400, thickness: .5, height: 6),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            _t('تطوير المهندس عبدالكريم  0933882167', size: 7.5, color: PdfColors.grey600),
            _t('صفحة ${c.pageNumber} من ${c.pagesCount}', size: 8, color: PdfColors.grey600, align: pw.TextAlign.left),
          ]),
        ]),
      );

  static pw.MultiPage _page(List<pw.Widget> Function(pw.Context) build) => pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(28),
        footer: _footer,
        build: build,
      );

  /// سعر الدولار للبند (للفواتير القديمة يُستنتج من سعرها وسعر صرفها)
  static double _usdOf(Row_ it, String invCur, double invRate) {
    if (it['usd_price'] != null) return dbl(it['usd_price']);
    return (invCur == 'USD' || invRate <= 0) ? dbl(it['unit_price']) : dbl(it['unit_price']) / invRate;
  }

  /// sypRate != null: إخراج الفاتورة بالليرة بسعر الصرف المحدد (التخزين يبقى بالدولار)
  static Future<List<pw.Widget>> _invoiceWidgets(int id, Map<String, String> shop, double? sypRate) async {
    final data = await DB.invoiceFull(id);
    final inv = data['invoice'] as Row_;
    final cust = data['customer'] as Row_;
    final items = (data['items'] as List).cast<Row_>();
    final st = await DB.statement(toI(cust['id']));
    final row = st.firstWhere((r) => r['type'] == 'invoice' && r['ref'] == inv['id']);
    final after = dbl(row['balance']);
    final before = after + dbl(row['debit']);
    final cur0 = str(inv['currency']);
    final invRate = dbl(inv['rate']);
    final syp = sypRate != null;
    final r = sypRate ?? 1;
    final cur = syp ? 'SYP' : cur0;
    final acct = str(cust['currency']);
    double unitOf(Row_ it) => syp ? rnd(conv(_usdOf(it, cur0, invRate), 'USD', 'SYP', r), 'SYP') : dbl(it['unit_price']);
    double lineOf(Row_ it) => syp ? unitOf(it) * toI(it['qty']) : dbl(it['line_total']);
    final total = syp ? items.fold<double>(0, (s, it) => s + lineOf(it)) : dbl(inv['total']);
    final balCur = syp ? 'SYP' : acct;
    double toBal(double v) => syp ? rnd(conv(v, acct, 'SYP', r), 'SYP') : v;
    const flex = [1, 4, 5, 3, 3];
    var n = 0;
    final dateOnly = fmtDate(inv['date']).split(' ').first;
    return [
      ..._header(shop, null),
      // رقم الفاتورة (شارة بارزة) + بيانات الزبون
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Container(
          width: 118,
          padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          decoration: pw.BoxDecoration(
            color: _tint,
            border: pw.Border.all(color: _accent, width: 1.3),
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
          ),
          child: pw.Column(children: [
            _t('فاتورة مبيعات', size: 10.5, bold: true, color: _accent, align: pw.TextAlign.center),
            pw.SizedBox(height: 2),
            _t('رقم', size: 8.5, color: PdfColors.grey700, align: pw.TextAlign.center),
            _t(invNo(inv['number']), size: 26, bold: true, color: _accent, align: pw.TextAlign.center),
            pw.SizedBox(height: 2),
            _t(dateOnly, size: 9.5, align: pw.TextAlign.center),
          ]),
        ),
        pw.SizedBox(width: 10),
        pw.Expanded(
          child: _box([
            _kv('الزبون', str(cust['name']), bold: true, size: 12.5),
            if (str(cust['phone']).isNotEmpty) _kv('الهاتف', str(cust['phone'])),
            if (str(cust['address']).isNotEmpty) _kv('العنوان', str(cust['address'])),
            _kv('وقت الإصدار', fmtDate(inv['date'])),
          ]),
        ),
      ]),
      pw.SizedBox(height: 12),
      _row(['#', 'المادة', 'الكمية', 'السعر', 'الإجمالي'], flex, head: true),
      for (final it in items)
        _row([
          '${++n}',
          str(it['product_name']),
          lineLabel(it),
          '${moneyC(unitOf(it), cur)}${it['input_unit'] == 'carton' ? ' /${str(it['pack_unit']).isEmpty ? 'كرتونة' : str(it['pack_unit'])}' : ' /قطعة'}',
          moneyC(lineOf(it), cur)
        ], flex, zebra: n.isEven),
      pw.SizedBox(height: 14),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: str(inv['note']).isEmpty
              ? pw.SizedBox()
              : _box([
                  _t('ملاحظات', bold: true, size: 10, color: _accent),
                  pw.SizedBox(height: 3),
                  _t(str(inv['note'])),
                ]),
        ),
        pw.SizedBox(width: 12),
        pw.SizedBox(
          width: 250,
          child: pw.Column(children: [
            _box([
              _kv('إجمالي الفاتورة', moneyC(total, cur), bold: true, size: 15, color: _accent),
              if (!syp && cur == 'USD' && cur != acct) _kv('سعر الصرف', '1\$ = ${money(inv['rate'])} ل.س'),
              if (!syp && cur == 'USD' && cur != acct) _kv('يُخصم من حساب الزبون', moneyC(row['debit'], acct)),
            ], outline: true),
            pw.SizedBox(height: 8),
            _box([
              _kv('الرصيد السابق', _bal(toBal(before), balCur), color: _balColor(toBal(before))),
              _kv('الرصيد النهائي', _bal(toBal(after), balCur), bold: true, size: 12.5, color: _balColor(toBal(after))),
            ]),
          ]),
        ),
      ]),
      if ((shop['footer'] ?? '').isNotEmpty) ...[
        pw.SizedBox(height: 18),
        pw.Center(child: _t(shop['footer']!, size: 10, color: _accent, bold: true, align: pw.TextAlign.center)),
      ],
    ];
  }

  /// فاتورة واحدة أو عدة فواتير مدمجة في ملف PDF واحد
  static Future<Uint8List> invoices(List<int> ids, {double? sypRate}) async {
    final shop = await DB.settings();
    _style(shop);
    final doc = pw.Document(theme: await _theme(shop['pdf_font'] ?? 'amiri'));
    final list = await DB.invoices(ids: ids);
    final sorted = list.map((e) => toI(e['id'])).toList();
    // مبلغ كل فاتورة وعملته في صفحة الملخص (بالليرة عند الإخراج بالليرة)
    final amt = <int, double>{};
    final curOf = <int, String>{};
    for (final e in list) {
      final id = toI(e['id']);
      if (sypRate == null) {
        amt[id] = dbl(e['total']);
        curOf[id] = str(e['currency']);
      } else {
        final its = ((await DB.invoiceFull(id))['items'] as List).cast<Row_>();
        amt[id] = its.fold<double>(0, (s, it) => s + rnd(conv(_usdOf(it, str(e['currency']), dbl(e['rate'])), 'USD', 'SYP', sypRate), 'SYP') * toI(it['qty']));
        curOf[id] = 'SYP';
      }
    }
    if (sorted.length > 1) {
      var n = 0;
      doc.addPage(_page(
        (_) {
          final totals = <String, double>{};
          for (final e in list) {
            final k = curOf[toI(e['id'])]!;
            totals[k] = (totals[k] ?? 0) + amt[toI(e['id'])]!;
          }
          return [
            ..._header(shop, 'ملخص الفواتير'),
            _row(['#', 'الزبون', 'رقم الفاتورة', 'التاريخ', 'المبلغ'], [1, 4, 3, 4, 3], head: true),
            for (final e in list)
              _row(['${++n}', str(e['customer_name']), '${e['number']}', fmtDate(e['date']), moneyC(amt[toI(e['id'])], curOf[toI(e['id'])])], [1, 4, 3, 4, 3], zebra: n.isEven),
            pw.SizedBox(height: 12),
            _box([
              _kv('عدد الفواتير', '${list.length}'),
              for (final k in totals.keys) _kv('المجموع (${curName(k)})', moneyC(totals[k], k), bold: true, size: 14, color: _accent),
            ], outline: true),
          ];
        },
      ));
    }
    for (final id in sorted) {
      final w = await _invoiceWidgets(id, shop, sypRate);
      doc.addPage(_page((_) => w));
    }
    return doc.save();
  }

  /// تقرير اليوم للمحاسب: صفحة ملخص (الفواتير والدفعات والمجاميع) ثم كل فاتورة بالتفصيل
  static Future<Uint8List> daily(List<int> invIds, List<Row_> pays) async {
    final shop = await DB.settings();
    _style(shop);
    final doc = pw.Document(theme: await _theme(shop['pdf_font'] ?? 'amiri'));
    final list = invIds.isEmpty ? <Row_>[] : await DB.invoices(ids: invIds);
    final sales = <String, double>{}, got = <String, double>{};
    for (final e in list) {
      sales[str(e['currency'])] = (sales[str(e['currency'])] ?? 0) + dbl(e['total']);
    }
    for (final x in pays) {
      got[str(x['currency'])] = (got[str(x['currency'])] ?? 0) + dbl(x['amount']);
    }
    String time(Object? d) => fmtDate(d).split(' ').last;
    var n1 = 0, n2 = 0;
    final today = fmtDate(DateTime.now().toIso8601String()).split(' ').first;
    doc.addPage(_page(
      (_) => [
        ..._header(shop, 'تقرير يوم $today'),
        _box([
          _kv('عدد الفواتير', '${list.length}'),
          for (final k in sales.keys) _kv('إجمالي المبيعات (${curName(k)})', moneyC(sales[k], k), bold: true, size: 12.5, color: _accent),
          _kv('عدد الدفعات المستلمة', '${pays.length}'),
          for (final k in got.keys) _kv('إجمالي الدفعات (${curName(k)})', moneyC(got[k], k), bold: true, size: 12.5, color: PdfColors.green800),
        ], outline: true),
        pw.SizedBox(height: 12),
        if (list.isNotEmpty) ...[
          _t('الفواتير', bold: true, size: 12, color: _accent),
          pw.SizedBox(height: 4),
          _row(['#', 'الزبون', 'الفاتورة', 'الوقت', 'المبلغ'], [1, 4, 2, 2, 3], head: true),
          for (final e in list)
            _row(['${++n1}', str(e['customer_name']), invNo(e['number']) + (e['edited_at'] == null ? '' : ' (معدّلة)'), time(e['date']), moneyC(e['total'], e['currency'])], [1, 4, 2, 2, 3], zebra: n1.isEven),
          pw.SizedBox(height: 12),
        ],
        if (pays.isNotEmpty) ...[
          _t('الدفعات المستلمة', bold: true, size: 12, color: PdfColors.green800),
          pw.SizedBox(height: 4),
          _row(['#', 'الزبون', 'الطريقة', 'الوقت', 'المبلغ'], [1, 4, 2, 2, 3], head: true),
          for (final x in pays) _row(['${++n2}', str(x['customer_name']), str(x['method']), time(x['date']), moneyC(x['amount'], x['currency'])], [1, 4, 2, 2, 3], zebra: n2.isEven),
        ],
        if (list.isEmpty && pays.isEmpty) _t('لا توجد حركات جديدة.'),
      ],
    ));
    for (final id in invIds) {
      final w = await _invoiceWidgets(id, shop, null);
      doc.addPage(_page((_) => w));
    }
    return doc.save();
  }

  /// كشف الحساب: الصفحة الأولى الكشف، ثم كل فاتورة موجودة فيه بالتفصيل (بالتسلسل)
  static Future<Uint8List> statement(int cid, {double? sypRate}) async {
    final shop = await DB.settings();
    _style(shop);
    final c = await DB.customer(cid);
    final st = await DB.statement(cid);
    final doc = pw.Document(theme: await _theme(shop['pdf_font'] ?? 'amiri'));
    const flex = [3, 5, 2, 2, 3];
    final acct = str(c['currency']);
    final syp = sypRate != null;
    final r = sypRate ?? 1;
    double cv(Object? v) => syp ? rnd(conv(dbl(v), acct, 'SYP', r), 'SYP') : dbl(v);
    String amount(Object? v) => money(cv(v));
    String balance(Object? v) => _bal(cv(v), syp ? 'SYP' : acct);
    final invIds = [for (final x in st) if (x['type'] == 'invoice') toI(x['ref'])];
    final sumInv = st.fold<double>(0, (s0, x) => s0 + cv(x['debit']));
    final sumPay = st.fold<double>(0, (s0, x) => s0 + cv(x['credit']));
    final curr = syp ? 'SYP' : acct;
    final balNow = cv(c['balance']);
    var k = 0;
    doc.addPage(_page(
      (_) => [
        ..._header(shop, syp ? 'كشف حساب (بالليرة السورية)' : 'كشف حساب'),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
            child: _box([
              _kv('الزبون', str(c['name']), bold: true, size: 13),
              if (str(c['phone']).isNotEmpty) _kv('الهاتف', str(c['phone'])),
              if (str(c['address']).isNotEmpty) _kv('العنوان', str(c['address'])),
              _kv('تاريخ الكشف', fmtDate(DateTime.now().toIso8601String())),
            ]),
          ),
          pw.SizedBox(width: 10),
          pw.SizedBox(
            width: 215,
            child: _box([
              _kv('إجمالي الفواتير', moneyC(sumInv, curr)),
              _kv('إجمالي الدفعات', moneyC(sumPay, curr)),
              pw.Divider(color: _accent, thickness: .6, height: 8),
              _kv('الرصيد الحالي', _bal(balNow, curr), bold: true, size: 12.5, color: _balColor(balNow)),
            ], outline: true),
          ),
        ]),
        pw.SizedBox(height: 12),
        _row(['التاريخ', 'البيان', 'فواتير', 'دفعات', 'الرصيد'], flex, head: true),
        for (final row in st)
          _row([
            row['date'] == '' ? '' : fmtDate(row['date']),
            str(row['desc']) + ((syp || str(row['orig']).isEmpty) ? '' : ' [${row['orig']}]'),
            dbl(row['debit']) == 0 ? '' : amount(row['debit']),
            dbl(row['credit']) == 0 ? '' : amount(row['credit']),
            balance(row['balance'])
          ], flex, nameCol: 1, zebra: (++k).isEven),
        if (invIds.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          _t('تتبع هذه الصفحة ${invIds.length} فاتورة بالتفصيل (كل فاتورة في صفحة مستقلة).', size: 9, color: PdfColors.grey700),
        ],
      ],
    ));
    for (final id in invIds) {
      final w = await _invoiceWidgets(id, shop, sypRate);
      doc.addPage(_page((_) => w));
    }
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
