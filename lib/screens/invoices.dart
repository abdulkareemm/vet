import 'package:flutter/material.dart';
import '../db.dart';
import '../pdf_service.dart';
import '../util.dart';

// ---------------- قائمة الفواتير + تحديد متعدد ودمج PDF ----------------
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key});
  @override
  State<InvoicesScreen> createState() => _IS();
}

class _IS extends State<InvoicesScreen> {
  String q = '';
  List<Row_> list = [];
  final Set<int> sel = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await DB.invoices(q: q);
    if (mounted) setState(() => list = r);
  }

  List<int> get ids => sel.toList();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(sel.isEmpty ? 'الفواتير' : 'محدد: ${sel.length}'), actions: [
          if (list.isNotEmpty)
            IconButton(
              tooltip: 'تحديد الكل',
              icon: const Icon(Icons.select_all),
              onPressed: () => setState(() => sel.length == list.length ? sel.clear() : sel.addAll(list.map((e) => toI(e['id'])))),
            ),
        ]),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add),
          label: const Text('فاتورة جديدة'),
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const NewInvoice()));
            load();
          },
        ),
        bottomNavigationBar: sel.isEmpty
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    Expanded(child: FilledButton.icon(icon: const Icon(Icons.print), label: const Text('طباعة (PDF واحد)'), onPressed: () => PdfService.run(context, () => PdfService.invoices(ids), 'invoices', print: true))),
                    const SizedBox(width: 8),
                    Expanded(child: FilledButton.tonalIcon(icon: const Icon(Icons.share), label: const Text('مشاركة / حفظ'), onPressed: () => PdfService.run(context, () => PdfService.invoices(ids), 'invoices', print: false))),
                  ]),
                ),
              ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث باسم الزبون أو رقم الفاتورة...', border: OutlineInputBorder()),
              onChanged: (v) {
                q = v;
                load();
              },
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('لا توجد فواتير'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final e = list[i];
                      final id = toI(e['id']);
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                        child: ListTile(
                          leading: Checkbox(value: sel.contains(id), onChanged: (v) => setState(() => v == true ? sel.add(id) : sel.remove(id))),
                          title: Text('فاتورة ${e['number']} - ${str(e['customer_name'])}'),
                          subtitle: Text(fmtDate(e['date'])),
                          trailing: Text(money(e['total']), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          onTap: () async {
                            await Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceDetail(id: id)));
                            sel.clear();
                            load();
                          },
                        ),
                      );
                    },
                  ),
          ),
        ]),
      );
}

// ---------------- تفاصيل فاتورة ----------------
class InvoiceDetail extends StatefulWidget {
  final int id;
  const InvoiceDetail({super.key, required this.id});
  @override
  State<InvoiceDetail> createState() => _ID();
}

class _ID extends State<InvoiceDetail> {
  Map<String, Object?>? d;

  @override
  void initState() {
    super.initState();
    DB.invoiceFull(widget.id).then((v) => mounted ? setState(() => d = v) : null);
  }

  @override
  Widget build(BuildContext context) {
    if (d == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final inv = d!['invoice'] as Row_;
    final cust = d!['customer'] as Row_;
    final items = (d!['items'] as List).cast<Row_>();
    return Scaffold(
      appBar: AppBar(title: Text('فاتورة رقم ${inv['number']}'), actions: [
        IconButton(icon: const Icon(Icons.print), tooltip: 'طباعة', onPressed: () => PdfService.run(context, () => PdfService.invoices([widget.id]), 'invoice-${inv['number']}', print: true)),
        IconButton(icon: const Icon(Icons.share), tooltip: 'مشاركة / حفظ PDF', onPressed: () => PdfService.run(context, () => PdfService.invoices([widget.id]), 'invoice-${inv['number']}', print: false)),
        IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (await confirm(context, 'حذف الفاتورة؟ سيتم إرجاع الكميات للمخزون وتعديل رصيد الزبون.')) {
                await DB.deleteInvoice(widget.id);
                if (context.mounted) Navigator.pop(context);
              }
            }),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        ListTile(title: Text(str(cust['name'])), subtitle: Text(fmtDate(inv['date'])), leading: const Icon(Icons.person)),
        const Divider(),
        for (final it in items)
          ListTile(
            title: Text(str(it['product_name'])),
            subtitle: Text('${lineLabel(it)}\nالسعر: ${money(it['unit_price'])} ${it['input_unit'] == 'carton' ? 'للكرتونة' : 'للقطعة'}'),
            isThreeLine: true,
            trailing: Text(money(it['line_total']), style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        const Divider(),
        ListTile(title: const Text('الإجمالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)), trailing: Text(money(inv['total']), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
        if (str(inv['note']).isNotEmpty) ListTile(title: Text('ملاحظات: ${inv['note']}')),
      ]),
    );
  }
}

// ---------------- اختيار زبون/مادة (بحث فوري) ----------------
Future<Row_?> pickFrom(BuildContext context, String title, Future<List<Row_>> Function(String q) loader, String Function(Row_) subtitle) =>
    showModalBottomSheet<Row_>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _Picker(title: title, loader: loader, subtitle: subtitle),
    );

class _Picker extends StatefulWidget {
  final String title;
  final Future<List<Row_>> Function(String) loader;
  final String Function(Row_) subtitle;
  const _Picker({required this.title, required this.loader, required this.subtitle});
  @override
  State<_Picker> createState() => _PK();
}

class _PK extends State<_Picker> {
  List<Row_> list = [];
  @override
  void initState() {
    super.initState();
    search('');
  }

  Future<void> search(String q) async {
    final r = await widget.loader(q);
    if (mounted) setState(() => list = r);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * .75,
          child: Column(children: [
            Padding(padding: const EdgeInsets.all(12), child: TextField(autofocus: true, decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: widget.title, border: const OutlineInputBorder()), onChanged: search)),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => ListTile(title: Text(str(list[i]['name'])), subtitle: Text(widget.subtitle(list[i])), onTap: () => Navigator.pop(context, list[i])),
              ),
            ),
          ]),
        ),
      );
}

// ---------------- نافذة إضافة بند (قطعة / كرتونة) ----------------
class ItemDialog extends StatefulWidget {
  final Row_ p;
  const ItemDialog({super.key, required this.p});
  @override
  State<ItemDialog> createState() => _ItD();
}

class _ItD extends State<ItemDialog> {
  bool carton = false;
  final qty = TextEditingController(text: '1');
  late final price = TextEditingController(text: numStr(dbl(widget.p['unit_price'])));

  int get ipc => toI(widget.p['items_per_carton']);
  int get q => (pnum(qty.text) ?? 0).toInt();
  double get pr => pnum(price.text) ?? 0;
  int get pieces => carton ? q * ipc : q;

  @override
  Widget build(BuildContext context) {
    final stock = toI(widget.p['stock_pieces']);
    return AlertDialog(
      title: Text(str(widget.p['name'])),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('المتوفر: ${stockLabel(stock, ipc)}'),
          const SizedBox(height: 10),
          const Text('وحدة الإدخال'),
          SegmentedButton<bool>(
            segments: const [ButtonSegment(value: false, label: Text('قطعة')), ButtonSegment(value: true, label: Text('كرتونة'))],
            selected: {carton},
            onSelectionChanged: (s) => setState(() {
              carton = s.first;
              price.text = numStr(dbl(widget.p[carton ? 'carton_price' : 'unit_price']));
            }),
          ),
          const SizedBox(height: 8),
          TextField(controller: qty, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: carton ? 'عدد الكراتين' : 'عدد القطع'), onChanged: (_) => setState(() {})),
          TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: carton ? 'سعر الكرتونة' : 'سعر القطعة'), onChanged: (_) => setState(() {})),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.teal.shade50, borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(carton ? '$q كرتونة × $ipc قطعة = $pieces قطعة' : '$pieces قطعة'),
              Text('الإجمالي: ${money(q * pr)}', style: const TextStyle(fontWeight: FontWeight.bold)),
              if (pieces > stock) const Text('⚠ الكمية أكبر من المتوفر في المخزون', style: TextStyle(color: Colors.orange)),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: q <= 0
              ? null
              : () => Navigator.pop<Row_>(context, {
                    'product_id': widget.p['id'],
                    'product_name': widget.p['name'],
                    'input_unit': carton ? 'carton' : 'piece',
                    'qty': q,
                    'items_per_carton': ipc,
                    'total_pieces': pieces,
                    'unit_price': pr,
                    'line_total': q * pr,
                  }),
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}

// ---------------- فاتورة جديدة ----------------
class NewInvoice extends StatefulWidget {
  final int? customerId;
  const NewInvoice({super.key, this.customerId});
  @override
  State<NewInvoice> createState() => _NI();
}

class _NI extends State<NewInvoice> {
  Row_? cust;
  final items = <Row_>[];
  final note = TextEditingController();
  bool saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.customerId != null) DB.customer(widget.customerId!).then((c) => mounted ? setState(() => cust = c) : null);
  }

  double get total => items.fold(0, (s, e) => s + dbl(e['line_total']));

  Future<void> pickCust() async {
    final c = await pickFrom(context, 'ابحث عن زبون...', (q) => DB.customers(q: q), (c) => 'الرصيد: ${money(c['balance'])}');
    if (c != null) setState(() => cust = c);
  }

  Future<void> addItem() async {
    final p = await pickFrom(context, 'ابحث عن مادة...', (q) => DB.products(q: q), (p) => '${money(p['unit_price'])} / قطعة  |  المتوفر: ${stockLabel(toI(p['stock_pieces']), toI(p['items_per_carton']))}');
    if (p == null || !mounted) return;
    final it = await showDialog<Row_>(context: context, builder: (_) => ItemDialog(p: p));
    if (it != null) setState(() => items.add(it));
  }

  Future<void> save() async {
    if (cust == null) return toast(context, 'اختر الزبون أولاً');
    if (items.isEmpty) return toast(context, 'أضف مادة واحدة على الأقل');
    setState(() => saving = true);
    final id = await DB.saveInvoice(toI(cust!['id']), note.text.trim(), items);
    final low = await DB.lowStock();
    if (!mounted) return;
    if (low.isNotEmpty) toast(context, '⚠ مواد منخفضة المخزون: ${low.take(3).map((e) => e['name']).join('، ')}');
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => InvoiceDetail(id: id)));
  }

  @override
  Widget build(BuildContext context) {
    final prev = cust == null ? 0.0 : dbl(cust!['balance']);
    return Scaffold(
      appBar: AppBar(title: const Text('فاتورة جديدة')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('إجمالي الفاتورة'), Text(money(total), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))]),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('الرصيد السابق'), Text(money(prev))]),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('الرصيد بعد الفاتورة'), Text(money(prev + total), style: TextStyle(fontWeight: FontWeight.bold, color: balColor(prev + total)))]),
            const SizedBox(height: 8),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: saving ? null : save, child: const Text('حفظ الفاتورة')),
          ]),
        ),
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.person),
            title: Text(cust == null ? 'اختر الزبون' : str(cust!['name'])),
            subtitle: cust == null ? null : Text('الرصيد الحالي: ${money(cust!['balance'])}'),
            trailing: const Icon(Icons.arrow_drop_down),
            onTap: pickCust,
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(icon: const Icon(Icons.add_shopping_cart), label: const Text('إضافة مادة'), onPressed: addItem),
        for (var i = 0; i < items.length; i++)
          Card(
            child: ListTile(
              title: Text(str(items[i]['product_name'])),
              subtitle: Text('${lineLabel(items[i])}\n${money(items[i]['unit_price'])} × ${items[i]['qty']}'),
              isThreeLine: true,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(money(items[i]['line_total']), style: const TextStyle(fontWeight: FontWeight.bold)),
                IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => items.removeAt(i))),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)', border: OutlineInputBorder())),
      ]),
    );
  }
}
