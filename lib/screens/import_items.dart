import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xml/xml.dart';
import '../db.dart';
import '../util.dart';

// ---------------- قراءة الملفات ----------------
List<List<String>> readXlsx(List<int> bytes) {
  final arc = ZipDecoder().decodeBytes(bytes);
  String text(ArchiveFile f) {
    final t = utf8.decode(f.content as List<int>, allowMalformed: true);
    return t.startsWith('\uFEFF') ? t.substring(1) : t; // بعض الملفات تبدأ بعلامة BOM
  }
  final shared = <String>[];
  for (final f in arc) {
    if (f.name == 'xl/sharedStrings.xml') {
      final doc = XmlDocument.parse(text(f));
      for (final si in doc.findAllElements('si')) {
        shared.add(si.findAllElements('t').map((e) => e.innerText).join());
      }
    }
  }
  final sheets = arc.where((f) => RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(f.name)).toList()
    ..sort((a, b) => a.name.compareTo(b.name));
  if (sheets.isEmpty) throw 'لم أجد ورقة بيانات في الملف';
  final doc = XmlDocument.parse(text(sheets.first));
  int colIndex(String ref) {
    var n = 0;
    for (final ch in ref.codeUnits) {
      if (ch >= 65 && ch <= 90) {
        n = n * 26 + (ch - 64);
      } else {
        break;
      }
    }
    return n - 1;
  }

  final out = <List<String>>[];
  for (final row in doc.findAllElements('row')) {
    final cells = <int, String>{};
    for (final c in row.findElements('c')) {
      final ref = c.getAttribute('r') ?? '';
      final t = c.getAttribute('t');
      String v;
      if (t == 's') {
        final i = int.tryParse(c.getElement('v')?.innerText ?? '') ?? -1;
        v = (i >= 0 && i < shared.length) ? shared[i] : '';
      } else if (t == 'inlineStr') {
        v = c.findAllElements('t').map((e) => e.innerText).join();
      } else {
        v = c.getElement('v')?.innerText ?? '';
      }
      if (ref.isNotEmpty) cells[colIndex(ref)] = v.trim();
    }
    if (cells.isEmpty) continue;
    final maxC = cells.keys.reduce((a, b) => a > b ? a : b);
    out.add([for (var i = 0; i <= maxC; i++) cells[i] ?? '']);
  }
  return out;
}

List<List<String>> readCsv(String s) {
  if (s.startsWith('\uFEFF')) s = s.substring(1);
  final firstLine = s.split('\n').first;
  final d = firstLine.contains('\t') ? '\t' : (firstLine.contains(';') && !firstLine.contains(',') ? ';' : ',');
  final rows = <List<String>>[];
  var row = <String>[];
  final cur = StringBuffer();
  var q = false;
  void endCell() {
    row.add(cur.toString().trim());
    cur.clear();
  }

  void endRow() {
    endCell();
    if (row.any((e) => e.isNotEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < s.length; i++) {
    final ch = s[i];
    if (q) {
      if (ch == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          cur.write('"');
          i++;
        } else {
          q = false;
        }
      } else {
        cur.write(ch);
      }
    } else if (ch == '"') {
      q = true;
    } else if (ch == d) {
      endCell();
    } else if (ch == '\n') {
      endRow();
    } else if (ch != '\r') {
      cur.write(ch);
    }
  }
  if (cur.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

// ---------------- فهم الأعمدة ----------------
String norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[\s_\-\.ـ]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي');

const _syn = <String, List<String>>{
  'name': ['الاسم', 'اسم', 'اسمالمادة', 'المادة', 'اسمالصنف', 'الصنف', 'name', 'item', 'product'],
  'category': ['التصنيف', 'الفئه', 'النوع', 'القسم', 'category'],
  'unit_price': ['سعرالقطعه', 'سعرالمفرد', 'سعرالوحده', 'سعرالمفرق', 'السعر', 'price', 'unitprice'],
  'carton_price': ['سعرالكرتونه', 'سعرالكرتون', 'سعرالجمله', 'cartonprice'],
  'items_per_carton': ['عددالعناصربالكرتونه', 'عددالعناصرفيالكرتونه', 'عددفيالكرتونه', 'قطعفيالكرتونه', 'عددالقطعبالكرتونه', 'عددالكرتونه', 'العددبالكرتونه', 'itemspercarton', 'ipc'],
  'stock': ['الكميه', 'الكميهبالقطع', 'المخزون', 'الرصيد', 'الكميهالمتوفره', 'stock', 'qty', 'quantity'],
  'min_stock': ['حدالتنبيه', 'الحدالادني', 'حدادني', 'min', 'minstock'],
  'currency': ['العمله', 'currency'],
  'pack_unit': ['الوحده', 'وحدهالتعبئه', 'نوعالتعبئه', 'نوعالعبوه', 'العبوه', 'packunit'],
};

String _cat(String v) => v.trim().isEmpty ? 'أخرى' : v.trim();

/// يحذف رقم/كود المادة من بداية الاسم: "01155-معلبات" ← "معلبات"
String stripCode(String s) => s.replaceFirst(RegExp(r'^\s*\d+\s*[-–—.:]\s*'), '').trim();

String _pack(String v) {
  final n = norm(v);
  for (final k in kPacks) {
    if (n == norm(k)) return k;
  }
  if (n.contains('علب')) return 'علبة';
  if (n.contains('كرتون')) return 'كرتونة';
  if (n.contains('طرد')) return 'طرد';
  if (n.contains('باكيت') || n.contains('باكت')) return 'باكيت';
  if (n.contains('كيس')) return 'كيس';
  if (n.contains('شوال')) return 'شوال';
  return 'كرتونة';
}

/// ملف "دليل المواد": عمود واحد، عناوين التصنيفات تبدأ بـ "- 01-" والمواد بـ "01155-"
bool looksLikeGuide(List<List<String>> t) {
  var codes = 0, total = 0;
  for (final r in t) {
    if (r.isEmpty || r.first.trim().isEmpty) continue;
    total++;
    if (RegExp(r'^\s*-?\s*\d+\s*-').hasMatch(r.first)) codes++;
  }
  return total > 3 && codes / total > 0.5 && t.where((r) => r.length > 2).length < total / 4;
}

Parsed parseGuide(List<List<String>> t) {
  final out = <Row_>[];
  var cat = 'أخرى';
  var skipped = 0;
  for (final r in t) {
    final raw = r.isEmpty ? '' : r.first.trim();
    if (raw.isEmpty || raw == 'دليل المواد' || raw == 'المادة') continue;
    if (raw.startsWith('-')) {
      final h = raw.replaceFirst(RegExp(r'^-\s*'), '');
      cat = stripCode(h).isEmpty ? h : stripCode(h);
      continue;
    }
    final name = stripCode(raw);
    if (name.isEmpty) {
      skipped++;
      continue;
    }
    out.add({'name': name, 'category': cat});
  }
  return Parsed(out, {'name', 'category'}, skipped);
}

String? _cur(String v) {
  final n = norm(v);
  if (n.isEmpty) return null;
  if (n.contains('ليره') || n.contains('ل.س') || n.contains('syp') || n == 'sp' || n.contains('سوري') || n == 'لس') return 'SYP';
  if (n.contains('دولار') || n.contains('usd') || n == r'$') return 'USD';
  return null;
}

class Parsed {
  final List<Row_> rows;
  final Set<String> cols;
  final int skipped;
  Parsed(this.rows, this.cols, this.skipped);
}

Parsed parseTable(List<List<String>> t, {required String defCur, required bool stockByCarton}) {
  if (looksLikeGuide(t)) return parseGuide(t);
  int hdr = -1;
  Map<String, int> idx = {};
  for (var r = 0; r < t.length && r < 6; r++) {
    final m = <String, int>{};
    for (var c = 0; c < t[r].length; c++) {
      final h = norm(t[r][c]);
      if (h.isEmpty) continue;
      for (final e in _syn.entries) {
        if (!m.containsKey(e.key) && e.value.map(norm).contains(h)) m[e.key] = c;
      }
    }
    if (m.containsKey('name')) {
      hdr = r;
      idx = m;
      break;
    }
  }
  if (hdr < 0) throw 'لم أجد عمود "الاسم" في الصف الأول من الملف. استخدم النموذج.';
  String cell(List<String> r, String k) => (idx[k] != null && idx[k]! < r.length) ? r[idx[k]!] : '';
  final out = <Row_>[];
  var skipped = 0;
  for (var i = hdr + 1; i < t.length; i++) {
    final r = t[i];
    final name = stripCode(cell(r, 'name'));
    if (name.isEmpty) {
      skipped++;
      continue;
    }
    final m = <String, Object?>{'name': name};
    if (idx.containsKey('category')) m['category'] = _cat(cell(r, 'category'));
    final cur = idx.containsKey('currency') ? (_cur(cell(r, 'currency')) ?? defCur) : defCur;
    if (idx.containsKey('pack_unit')) m['pack_unit'] = _pack(cell(r, 'pack_unit'));
    final ipc = (pnum(cell(r, 'items_per_carton')) ?? 0).toInt();
    if (idx.containsKey('items_per_carton')) m['items_per_carton'] = ipc < 1 ? 1 : ipc;
    final n = ipc < 1 ? 1 : ipc;
    var unit = pnum(cell(r, 'unit_price'));
    var carton = pnum(cell(r, 'carton_price'));
    if (unit == null && carton != null && idx.containsKey('items_per_carton')) unit = carton / n;
    if (carton == null && unit != null) carton = unit * n;
    if (unit != null) m['unit_price'] = unit;
    if (carton != null) m['carton_price'] = carton;
    if (idx.containsKey('currency') || unit != null || carton != null) m['currency'] = cur;
    if (idx.containsKey('stock')) {
      final q = pnum(cell(r, 'stock')) ?? 0;
      m['stock_pieces'] = (stockByCarton ? q * n : q).toInt();
    }
    if (idx.containsKey('min_stock')) m['min_stock'] = (pnum(cell(r, 'min_stock')) ?? 0).toInt();
    out.add(m);
  }
  return Parsed(out, idx.keys.toSet(), skipped);
}

// ---------------- الشاشة ----------------
class ImportItems extends StatefulWidget {
  const ImportItems({super.key});
  @override
  State<ImportItems> createState() => _II();
}

class _II extends State<ImportItems> {
  List<List<String>>? table;
  String fileName = '';
  String defCur = 'USD';
  bool stockByCarton = false;
  bool update = true;
  Parsed? parsed;
  String? error;
  bool busy = false;

  void reparse() {
    if (table == null) return;
    try {
      parsed = parseTable(table!, defCur: defCur, stockByCarton: stockByCarton);
      error = null;
    } catch (e) {
      parsed = null;
      error = '$e';
    }
  }

  Future<void> pick() async {
    final r = await FilePicker.platform.pickFiles();
    final path = r?.files.single.path;
    if (path == null) return;
    final ext = path.split('.').last.toLowerCase();
    try {
      final f = File(path);
      if (ext == 'xlsx') {
        table = readXlsx(await f.readAsBytes());
      } else if (ext == 'csv' || ext == 'txt') {
        table = readCsv(utf8.decode(await f.readAsBytes(), allowMalformed: true));
      } else {
        throw ext == 'xls' ? 'صيغة xls القديمة غير مدعومة. افتح الملف في Excel واحفظه بصيغة xlsx ثم أعد المحاولة.' : 'اختر ملف Excel بصيغة xlsx أو ملف CSV.';
      }
      fileName = path.split('/').last;
      reparse();
    } catch (e) {
      table = null;
      parsed = null;
      error = '$e';
    }
    if (mounted) setState(() {});
  }

  Future<void> template() async {
    const csv = '\uFEFFالاسم,التصنيف,سعر القطعة,سعر الكرتونة,عدد العناصر بالكرتونة,الكمية بالقطع,حد التنبيه,العملة\n'
        'طعام قطط رويال كانين 2كغ,طعام قطط,12,140,12,120,24,USD\n'
        'رمل قطط 10 ليتر,رمل,50000,540000,12,60,12,SYP\n';
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/نموذج_المواد.csv');
    await f.writeAsString(csv);
    await Share.shareXFiles([XFile(f.path)], text: 'نموذج استيراد المواد');
  }

  Future<void> doImport() async {
    final p = parsed!;
    setState(() => busy = true);
    final (a, u, s) = await DB.importProducts(p.rows, update: update);
    if (!mounted) return;
    setState(() => busy = false);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تم الاستيراد'),
        content: Text('أُضيفت: $a مادة\nحُدّثت: $u مادة\nتُخطّيت (موجودة مسبقاً): $s'),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = parsed;
    const names = {
      'name': 'الاسم',
      'category': 'التصنيف',
      'unit_price': 'سعر القطعة',
      'carton_price': 'سعر الكرتونة',
      'items_per_carton': 'عدد العناصر بالكرتونة',
      'stock': 'الكمية',
      'min_stock': 'حد التنبيه',
      'currency': 'العملة',
      'pack_unit': 'نوع العبوة',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('استيراد مواد من Excel')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('جهّز ملف Excel (xlsx) أو CSV، الصف الأول عناوين الأعمدة. المطلوب عمود "الاسم" فقط، والباقي اختياري: التصنيف، سعر القطعة، سعر الكرتونة، عدد العناصر بالكرتونة، الكمية، حد التنبيه، العملة.'),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: OutlinedButton.icon(icon: const Icon(Icons.download), label: const Text('تحميل نموذج'), onPressed: template)),
          const SizedBox(width: 8),
          Expanded(child: FilledButton.icon(icon: const Icon(Icons.folder_open), label: const Text('اختيار ملف'), onPressed: pick)),
        ]),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(error!, style: const TextStyle(color: Colors.red))),
        if (p != null) ...[
          const Divider(height: 32),
          Text('الملف: $fileName', style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('الأعمدة المفهومة: ${p.cols.map((k) => names[k]).join('، ')}'),
          Text('عدد المواد: ${p.rows.length}${p.skipped > 0 ? '   (صفوف فارغة متخطّاة: ${p.skipped})' : ''}'),
          const SizedBox(height: 12),
          if (!p.cols.contains('currency') && (p.cols.contains('unit_price') || p.cols.contains('carton_price'))) ...[
            const Text('عملة الأسعار في الملف'),
            SegmentedButton<String>(
              segments: [for (final k in kCurs) ButtonSegment(value: k, label: Text(curName(k)))],
              selected: {defCur},
              onSelectionChanged: (v) => setState(() {
                defCur = v.first;
                reparse();
              }),
            ),
            const SizedBox(height: 8),
          ],
          if (p.cols.contains('stock')) ...[
            const Text('الكمية في الملف مكتوبة بـ'),
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: false, label: Text('قطع')), ButtonSegment(value: true, label: Text('كراتين'))],
              selected: {stockByCarton},
              onSelectionChanged: (v) => setState(() {
                stockByCarton = v.first;
                reparse();
              }),
            ),
            const SizedBox(height: 8),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('تحديث المواد الموجودة بنفس الاسم'),
            subtitle: const Text('إذا أُطفئ، تُتخطّى المواد الموجودة'),
            value: update,
            onChanged: (v) => setState(() => update = v),
          ),
          const Text('معاينة (أول 5 مواد):', style: TextStyle(fontWeight: FontWeight.bold)),
          for (final r in p.rows.take(5))
            Card(
              child: ListTile(
                dense: true,
                title: Text(str(r['name'])),
                subtitle: Text([
                  if (r['category'] != null) str(r['category']),
                  if (r['unit_price'] != null) 'قطعة: ${moneyC(r['unit_price'], r['currency'])}',
                  if (r['carton_price'] != null) 'كرتونة: ${moneyC(r['carton_price'], r['currency'])}',
                  if (r['stock_pieces'] != null) 'المخزون: ${r['stock_pieces']} قطعة',
                ].join('  |  ')),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.check),
            label: Text(busy ? 'جارٍ الاستيراد...' : 'استيراد ${p.rows.length} مادة'),
            onPressed: (busy || p.rows.isEmpty) ? null : doImport,
          ),
        ],
      ]),
    );
  }
}
