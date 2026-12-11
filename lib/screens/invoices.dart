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
                          subtitle: Text('${fmtDate(e['date'])}${e['edited_at'] == null ? '' : '  •  معدّلة'}'),
                          trailing: Text(moneyC(e['total'], e['currency']), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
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
    load();
  }

  Future<void> load() async {
    final v = await DB.invoiceFull(widget.id);
    if (mounted) setState(() => d = v);
  }

  @override
  Widget build(BuildContext context) {
    if (d == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final inv = d!['invoice'] as Row_;
    final cust = d!['customer'] as Row_;
    final items = (d!['items'] as List).cast<Row_>();
    final cur = str(inv['currency']);
    return Scaffold(
      appBar: AppBar(title: Text('فاتورة رقم ${inv['number']}'), actions: [
        IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'تعديل الفاتورة',
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => NewInvoice(editId: widget.id)));
              load();
            }),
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
        ListTile(
          title: Text(str(cust['name'])),
          subtitle: Text([
            fmtDate(inv['date']),
            if (inv['edited_at'] != null) 'عُدّلت: ${fmtDate(inv['edited_at'])}',
            'العملة: ${curName(cur)}${dbl(inv['rate']) > 1 ? '  |  1\$ = ${money(inv['rate'])} ل.س' : ''}',
          ].join('\n')),
          isThreeLine: true,
          leading: const Icon(Icons.person),
        ),
        const Divider(),
        for (final it in items)
          ListTile(
            title: Text(str(it['product_name'])),
            subtitle: Text('${lineLabel(it)}\nالسعر: ${moneyC(it['unit_price'], cur)} ${it['input_unit'] == 'carton' ? 'لل${str(it['pack_unit'])}' : 'للقطعة'}'),
            isThreeLine: true,
            trailing: Text(moneyC(it['line_total'], cur), style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        const Divider(),
        ListTile(title: const Text('الإجمالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)), trailing: Text(moneyC(inv['total'], cur), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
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

// ---------------- نافذة إضافة/تعديل بند (قطعة / كرتونة + سعر قابل للتعديل) ----------------
// p: المادة وأسعارها محوّلة مسبقاً لعملة الفاتورة (p['currency'] = عملة الفاتورة)
class ItemDialog extends StatefulWidget {
  final Row_ p;
  final Row_? initial;
  const ItemDialog({super.key, required this.p, this.initial});
  @override
  State<ItemDialog> createState() => _ItD();
}

class _ItD extends State<ItemDialog> {
  bool carton = false;
  late final TextEditingController qty;
  late final TextEditingController price;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    carton = i != null && i['input_unit'] == 'carton';
    qty = TextEditingController(text: i == null ? '1' : '${i['qty']}');
    price = TextEditingController(text: i == null ? numStr(dbl(widget.p['unit_price'])) : numStr(dbl(i['unit_price'])));
  }

  String get cur => str(widget.p['currency']);
  double get basePrice => dbl(widget.p[carton ? 'carton_price' : 'unit_price']);
  int get ipc => toI(widget.p['items_per_carton']);
  String get pack => str(widget.p['pack_unit']).isEmpty ? 'كرتونة' : str(widget.p['pack_unit']);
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
          Text('المتوفر: ${stockLabel(stock, ipc, widget.p['pack_unit'])}'),
          const SizedBox(height: 10),
          const Text('وحدة الإدخال'),
          SegmentedButton<bool>(
            segments: [const ButtonSegment(value: false, label: Text('قطعة')), ButtonSegment(value: true, label: Text(pack))],
            selected: {carton},
            onSelectionChanged: (s) => setState(() {
              carton = s.first;
              price.text = numStr(basePrice);
            }),
          ),
          const SizedBox(height: 8),
          TextField(controller: qty, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: carton ? 'عدد ال$pack' : 'عدد القطع'), onChanged: (_) => setState(() {})),
          TextField(
              controller: price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: '${carton ? 'سعر بيع ال$pack' : 'سعر بيع القطعة'} (${curSym(cur)}) - قابل للتعديل'),
              onChanged: (_) => setState(() {})),
          Row(children: [
            Expanded(child: Text('السعر الأساسي: ${moneyC(basePrice, cur)}', style: TextStyle(fontSize: 12, color: Colors.grey.shade600))),
            if ((pr - basePrice).abs() > 0.0001) ...[
              const Text('سعر معدّل', style: TextStyle(color: Colors.orange, fontSize: 12, fontWeight: FontWeight.bold)),
              TextButton(onPressed: () => setState(() => price.text = numStr(basePrice)), child: const Text('إرجاع')),
            ],
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(carton ? '$q $pack × $ipc قطعة = $pieces قطعة' : '$pieces قطعة'),
              Text('الإجمالي: ${moneyC(q * pr, cur)}', style: const TextStyle(fontWeight: FontWeight.bold)),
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
                    'pack_unit': pack,
                  }),
          child: Text(widget.initial == null ? 'إضافة' : 'حفظ'),
        ),
      ],
    );
  }
}

// ---------------- فاتورة جديدة / تعديل فاتورة ----------------
class NewInvoice extends StatefulWidget {
  final int? customerId;
  final int? editId;
  const NewInvoice({super.key, this.customerId, this.editId});
  @override
  State<NewInvoice> createState() => _NI();
}

class _NI extends State<NewInvoice> {
  Row_? cust;
  List<Row_> items = [];
  final note = TextEditingController();
  final rateCtl = TextEditingController();
  String currency = 'USD';
  double rate = 1;
  double appliedRate = 1;
  final Map<int, int> orig = {}; // كميات الفاتورة الأصلية (عند التعديل) لحساب المتوفر
  int? origCustId;
  double origContribution = 0; // أثر الفاتورة الأصلية على رصيد زبونها
  int? invNumber;
  bool saving = false, ready = false;

  bool get editing => widget.editId != null;
  String get acct => cust == null ? currency : str(cust!['currency']);
  double get total => items.fold(0.0, (s, e) => s + dbl(e['line_total']));

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    rate = await DB.rate();
    if (editing) {
      final d = await DB.invoiceFull(widget.editId!);
      final inv = d['invoice'] as Row_;
      cust = await DB.customer(toI(inv['customer_id']));
      items = (d['items'] as List).map((e) => Map<String, Object?>.from(e as Map)).toList();
      for (final it in items) {
        final k = toI(it['product_id']);
        orig[k] = (orig[k] ?? 0) + toI(it['total_pieces']);
      }
      note.text = str(inv['note']);
      currency = str(inv['currency']);
      rate = dbl(inv['rate']);
      invNumber = toI(inv['number']);
      origCustId = toI(inv['customer_id']);
      origContribution = conv(dbl(inv['total']), currency, str(cust!['currency']), rate);
    } else if (widget.customerId != null) {
      cust = await DB.customer(widget.customerId!);
      currency = str(cust!['currency']);
    }
    rateCtl.text = numStr(rate);
    appliedRate = rate;
    if (mounted) setState(() => ready = true);
  }

  double get baseBalance {
    if (cust == null) return 0;
    final b = dbl(cust!['balance']);
    return (editing && toI(cust!['id']) == origCustId) ? b + origContribution : b;
  }

  Row_ priced(Row_ p) {
    final pc = str(p['currency']);
    return {
      ...p,
      'currency': currency,
      'unit_price': rnd(conv(dbl(p['unit_price']), pc, currency, rate), currency),
      'carton_price': rnd(conv(dbl(p['carton_price']), pc, currency, rate), currency),
      'stock_pieces': toI(p['stock_pieces']) + (orig[toI(p['id'])] ?? 0),
    };
  }

  Future<void> reprice() async {
    for (var i = 0; i < items.length; i++) {
      final prod = await DB.product(toI(items[i]['product_id']));
      if (prod == null) continue;
      final key = items[i]['input_unit'] == 'carton' ? 'carton_price' : 'unit_price';
      final price = rnd(conv(dbl(prod[key]), str(prod['currency']), currency, rate), currency);
      items[i] = {...items[i], 'unit_price': price, 'line_total': price * toI(items[i]['qty'])};
    }
    appliedRate = rate;
    if (mounted) setState(() {});
  }

  Future<void> setCurrency(String c) async {
    if (c == currency) return;
    if (items.isNotEmpty && !await confirm(context, 'سيتم إعادة حساب أسعار البنود بالعملة الجديدة (تعديلات الأسعار اليدوية ستُلغى). متابعة؟')) return;
    setState(() => currency = c);
    await reprice();
  }

  Future<void> pickCust() async {
    final c = await pickFrom(context, 'ابحث عن زبون...', (q) => DB.customers(q: q), (c) => 'الرصيد: ${moneyS(c['balance'], c['currency'])}');
    if (c == null) return;
    setState(() => cust = c);
    if (items.isEmpty && str(c['currency']) != currency) setState(() => currency = str(c['currency']));
  }

  Future<void> addItem() async {
    final p = await pickFrom(
        context,
        'ابحث عن مادة...',
        (q) => DB.products(q: q),
        (p) => '${moneyC(p['unit_price'], p['currency'])} / قطعة  |  المتوفر: ${stockLabel(toI(p['stock_pieces']), toI(p['items_per_carton']), p['pack_unit'])}');
    if (p == null || !mounted) return;
    if (rate <= 1 && str(p['currency']) != currency) {
      toast(context, 'حدّد سعر الصرف أولاً (أعلى الشاشة)');
      return;
    }
    final it = await showDialog<Row_>(context: context, builder: (_) => ItemDialog(p: priced(p)));
    if (it != null) setState(() => items.add(it));
  }

  Future<void> editItem(int i) async {
    final prod = await DB.product(toI(items[i]['product_id']));
    if (prod == null) return toast(context, 'المادة محذوفة، احذف البند وأضفه من جديد');
    if (!mounted) return;
    final it = await showDialog<Row_>(context: context, builder: (_) => ItemDialog(p: priced(prod), initial: items[i]));
    if (it != null) setState(() => items[i] = it);
  }

  Future<void> save() async {
    if (cust == null) return toast(context, 'اختر الزبون أولاً');
    if (items.isEmpty) return toast(context, 'أضف مادة واحدة على الأقل');
    if (currency != acct && rate <= 1) return toast(context, 'حدّد سعر الصرف أولاً');
    setState(() => saving = true);
    final cid = toI(cust!['id']);
    if (editing) {
      await DB.updateInvoice(widget.editId!, cid, note.text.trim(), currency, rate, items);
      if (mounted) Navigator.pop(context, true);
      return;
    }
    final id = await DB.saveInvoice(cid, note.text.trim(), currency, rate, items);
    final low = await DB.lowStock();
    if (!mounted) return;
    if (low.isNotEmpty) toast(context, '⚠ مواد منخفضة المخزون: ${low.take(3).map((e) => e['name']).join('، ')}');
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => InvoiceDetail(id: id)));
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final prev = baseBalance;
    final inAcct = rnd(conv(total, currency, acct, rate), acct);
    final after = prev - inAcct;
    final rateChanged = items.isNotEmpty && rate != appliedRate;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'تعديل فاتورة رقم $invNumber' : 'فاتورة جديدة')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('إجمالي الفاتورة'), Text(moneyC(total, currency), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))]),
            if (currency != acct) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('يُخصم من حساب الزبون'), Text(moneyC(inAcct, acct))]),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('الرصيد السابق'), Text(moneyS(prev, acct))]),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('الرصيد بعد الفاتورة'), Text(moneyS(after, acct), style: TextStyle(fontWeight: FontWeight.bold, color: balColor(after)))]),
            const SizedBox(height: 8),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: saving ? null : save, child: Text(editing ? 'حفظ التعديلات' : 'حفظ الفاتورة')),
          ]),
        ),
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.person),
            title: Text(cust == null ? 'اختر الزبون' : str(cust!['name'])),
            subtitle: cust == null ? null : Text('الرصيد الحالي: ${moneyS(cust!['balance'], cust!['currency'])}'),
            trailing: const Icon(Icons.arrow_drop_down),
            onTap: pickCust,
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('عملة الفاتورة'),
              SegmentedButton<String>(
                segments: [for (final k in kCurs) ButtonSegment(value: k, label: Text(curName(k)))],
                selected: {currency},
                onSelectionChanged: (v) => setCurrency(v.first),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: rateCtl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'سعر الصرف: 1 دولار = ؟ ليرة', isDense: true, border: OutlineInputBorder()),
                    onChanged: (v) {
                      final r = pnum(v);
                      if (r != null && r > 0) setState(() => rate = r);
                    },
                  ),
                ),
                if (rateChanged) Padding(padding: const EdgeInsets.only(right: 8), child: FilledButton.tonal(onPressed: reprice, child: const Text('تطبيق على البنود'))),
              ]),
              if (rateChanged) const Text('غيّرت سعر الصرف: اضغط "تطبيق على البنود" لإعادة حساب الأسعار (تُلغى التعديلات اليدوية).', style: TextStyle(fontSize: 12, color: Colors.orange)),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(icon: const Icon(Icons.add_shopping_cart), label: const Text('إضافة مادة'), onPressed: addItem),
        for (var i = 0; i < items.length; i++)
          Card(
            child: ListTile(
              onTap: () => editItem(i),
              title: Text(str(items[i]['product_name'])),
              subtitle: Text('${lineLabel(items[i])}\n${moneyC(items[i]['unit_price'], currency)} × ${items[i]['qty']}  (اضغط للتعديل)'),
              isThreeLine: true,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(moneyC(items[i]['line_total'], currency), style: const TextStyle(fontWeight: FontWeight.bold)),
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
