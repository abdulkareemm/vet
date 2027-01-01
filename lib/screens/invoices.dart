import 'package:flutter/material.dart';
import '../db.dart';
import '../export_syp.dart';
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
                    Expanded(child: FilledButton.icon(icon: const Icon(Icons.print), label: const Text('طباعة'), onPressed: () => PdfService.run(context, () => PdfService.invoices(ids), 'فواتير_${ids.length}', print: true))),
                    const SizedBox(width: 6),
                    Expanded(child: FilledButton.tonalIcon(icon: const Icon(Icons.share), label: const Text('مشاركة'), onPressed: () => PdfService.run(context, () => PdfService.invoices(ids), 'فواتير_${ids.length}', print: false))),
                    const SizedBox(width: 6),
                    Expanded(child: FilledButton.tonalIcon(icon: const Icon(Icons.currency_exchange), label: const Text('بالليرة'), onPressed: () => exportSyp(context, (r) => PdfService.invoices(ids, sypRate: r), 'فواتير_${ids.length}_بالليرة'))),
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
                          title: Text('فاتورة ${invNo(e['number'])} - ${str(e['customer_name'])}'),
                          subtitle: Text('${fmtDate(e['date'])}${e['edited_at'] == null ? '' : '  •  معدّلة'}${e['sent_at'] == null ? '' : '  •  ✓ أُرسلت للمحاسب'}'),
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

/// اسم ملف الفاتورة: فاتورة_0005_اسم_الزبون
String invFile(Row_ inv, Row_ cust, {bool syp = false}) => 'فاتورة_${invNo(inv['number'])}_${safeName(str(cust['name']))}${syp ? '_بالليرة' : ''}';

// ---------------- تفاصيل فاتورة ----------------
class InvoiceDetail extends StatefulWidget {
  final int id;
  const InvoiceDetail({super.key, required this.id});
  @override
  State<InvoiceDetail> createState() => _ID();
}

class _ID extends State<InvoiceDetail> {
  Map<String, Object?>? d;
  InvDiff? diff;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final v = await DB.invoiceFull(widget.id);
    final df = await DB.diffFor(widget.id);
    if (mounted) setState(() {
      d = v;
      diff = df;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (d == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final inv = d!['invoice'] as Row_;
    final cust = d!['customer'] as Row_;
    final items = (d!['items'] as List).cast<Row_>();
    final cur = str(inv['currency']);
    return Scaffold(
      appBar: AppBar(title: Text('فاتورة رقم ${invNo(inv['number'])}'), actions: [
        IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'تعديل الفاتورة',
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => NewInvoice(editId: widget.id)));
              load();
            }),
        IconButton(icon: const Icon(Icons.print), tooltip: 'طباعة', onPressed: () => PdfService.run(context, () => PdfService.invoices([widget.id]), invFile(inv, cust), print: true)),
        IconButton(icon: const Icon(Icons.share), tooltip: 'مشاركة / حفظ PDF', onPressed: () => PdfService.run(context, () => PdfService.invoices([widget.id]), invFile(inv, cust), print: false)),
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
        if (diff != null && diff!.changed)
          Card(
            color: Colors.orange.shade50,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.orange.shade800, width: 1.2)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('⚠ معدّلة بعد إرسالها للمحاسب', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange.shade900)),
                const SizedBox(height: 4),
                for (final l in diff!.lines) Text('• $l', style: const TextStyle(color: Colors.black87, fontSize: 13)),
              ]),
            ),
          ),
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
            subtitle: Text('${lineLabel(it)}\nالسعر: ${moneyC(it['unit_price'], cur)} ${it['input_unit'] == 'carton' ? 'لل${str(it['pack_unit'])}' : 'للقطعة'}${(cur != 'USD' && it['usd_price'] != null) ? '  (${moneyC(it['usd_price'], 'USD')})' : ''}'),
            isThreeLine: true,
            trailing: Text(moneyC(it['line_total'], cur), style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        const Divider(),
        ListTile(title: const Text('الإجمالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)), trailing: Text(moneyC(inv['total'], cur), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
        if (str(inv['note']).isNotEmpty) ListTile(title: Text('ملاحظات: ${inv['note']}')),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.currency_exchange),
          label: const Text('إخراج الفاتورة بالليرة السورية'),
          onPressed: () => exportSyp(context, (r) => PdfService.invoices([widget.id], sypRate: r), invFile(inv, cust, syp: true)),
        ),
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

// ---------------- نافذة إضافة/تعديل بند ----------------
// الإدخال دائماً بالدولار (p أسعارها بالدولار)، والعرض في الفاتورة بعملة الفاتورة (دولار أو ليرة) حسب سعر الصرف
class ItemDialog extends StatefulWidget {
  final Row_ p;
  final Row_? initial;
  final String invCur;
  final double rate;
  const ItemDialog({super.key, required this.p, required this.invCur, required this.rate, this.initial});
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
    qty = TextEditingController(text: i == null ? '' : '${i['qty']}');
    price = TextEditingController(text: i == null ? numStr0(dbl(widget.p['unit_price'])) : numStr0(dbl(i['usd_price'])));
  }

  double get basePrice => dbl(widget.p[carton ? 'carton_price' : 'unit_price']);
  String get baseText => numStr0(basePrice);
  int get ipc => toI(widget.p['items_per_carton']);
  String get pack => str(widget.p['pack_unit']).isEmpty ? 'كرتونة' : str(widget.p['pack_unit']);
  int get q => (pnum(qty.text) ?? 0).toInt();
  double get usd => pnum(price.text) ?? 0;
  int get pieces => carton ? q * ipc : q;
  String get inv => widget.invCur;
  double get unitInv => rnd(conv(usd, 'USD', inv, widget.rate), inv);
  double get lineInv => unitInv * q;
  bool get noRate => inv != 'USD' && widget.rate <= 1;

  @override
  Widget build(BuildContext context) {
    final stock = toI(widget.p['stock_pieces']);
    return AlertDialog(
      title: Text(str(widget.p['name'])),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('المتوفر: ${stockLabel(stock, ipc, pack)}'),
          const SizedBox(height: 10),
          const Text('وحدة الإدخال'),
          SegmentedButton<bool>(
            segments: [const ButtonSegment(value: false, label: Text('قطعة')), ButtonSegment(value: true, label: Text(pack))],
            selected: {carton},
            onSelectionChanged: (s) => setState(() {
              carton = s.first;
              price.text = baseText;
            }),
          ),
          const SizedBox(height: 8),
          TextField(controller: qty, autofocus: true, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: carton ? 'عدد ال$pack' : 'عدد القطع'), onChanged: (_) => setState(() {})),
          TextField(
              controller: price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: '${carton ? 'سعر ال$pack' : 'سعر القطعة'} بالدولار (\$) - قابل للتعديل'),
              onChanged: (_) => setState(() {})),
          Row(children: [
            Expanded(child: Text('السعر الأساسي: ${moneyC(basePrice, 'USD')}', style: TextStyle(fontSize: 12, color: Colors.grey.shade600))),
            if ((usd - basePrice).abs() > 0.0001) ...[
              const Text('سعر معدّل', style: TextStyle(color: Colors.orange, fontSize: 12, fontWeight: FontWeight.bold)),
              TextButton(onPressed: () => setState(() => price.text = baseText), child: const Text('إرجاع')),
            ],
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(carton ? '$q $pack × $ipc قطعة = $pieces قطعة' : '$pieces قطعة'),
              if (inv != 'USD') Text('السعر في الفاتورة: ${moneyC(unitInv, inv)} ${carton ? 'لل$pack' : 'للقطعة'}'),
              Text('الإجمالي: ${moneyC(lineInv, inv)}', style: const TextStyle(fontWeight: FontWeight.bold)),
              if (noRate) const Text('⚠ حدّد سعر الصرف في الفاتورة أولاً', style: TextStyle(color: Colors.orange)),
              if (pieces > stock) const Text('⚠ الكمية أكبر من المتوفر في المخزون', style: TextStyle(color: Colors.orange)),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: (q <= 0 || noRate)
              ? null
              : () => Navigator.pop<Row_>(context, {
                    'product_id': widget.p['id'],
                    'product_name': widget.p['name'],
                    'input_unit': carton ? 'carton' : 'piece',
                    'qty': q,
                    'items_per_carton': ipc,
                    'total_pieces': pieces,
                    'usd_price': usd,
                    'unit_price': unitInv,
                    'line_total': lineInv,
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
  String currency = 'USD'; // عملة تفاصيل الفاتورة (ما يظهر للزبون)
  double rate = 1;
  final Map<int, int> orig = {}; // كميات الفاتورة الأصلية (عند التعديل) لحساب المتوفر
  int? origCustId;
  double origContribution = 0; // أثر الفاتورة الأصلية على رصيد زبونها
  int? invNumber;
  String origCur = 'USD';
  bool saving = false, ready = false;

  bool get editing => widget.editId != null;
  String get acct => cust == null ? currency : str(cust!['currency']);
  double get total => items.fold(0.0, (s, e) => s + dbl(e['line_total']));
  // بطاقة العملة تظهر فقط للفواتير القديمة بالليرة أو لزبون حسابه بالليرة. الفواتير الجديدة تُخزَّن بالدولار دائماً
  bool get showCur => origCur != 'USD' || acct != 'USD';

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
      currency = str(inv['currency']);
      rate = dbl(inv['rate']);
      items = (d['items'] as List).map((e) => Map<String, Object?>.from(e as Map)).toList();
      for (final it in items) {
        final k = toI(it['product_id']);
        orig[k] = (orig[k] ?? 0) + toI(it['total_pieces']);
        if (it['usd_price'] == null) {
          it['usd_price'] = (currency == 'USD' || rate <= 0) ? dbl(it['unit_price']) : dbl(it['unit_price']) / rate;
        }
      }
      note.text = str(inv['note']);
      invNumber = toI(inv['number']);
      origCur = currency;
      origCustId = toI(inv['customer_id']);
      origContribution = conv(dbl(inv['total']), currency, str(cust!['currency']), rate);
    } else if (widget.customerId != null) {
      cust = await DB.customer(widget.customerId!);
    }
    rateCtl.text = numStr(rate);
    if (mounted) setState(() => ready = true);
  }

  double get baseBalance {
    if (cust == null) return 0;
    final b = dbl(cust!['balance']);
    return (editing && toI(cust!['id']) == origCustId) ? b + origContribution : b;
  }

  /// أسعار المادة بالدولار (الإدخال دائماً بالدولار)
  Row_ priced(Row_ p) {
    final pc = str(p['currency']);
    return {
      ...p,
      'currency': 'USD',
      'unit_price': rnd(conv(dbl(p['unit_price']), pc, 'USD', rate), 'USD'),
      'carton_price': rnd(conv(dbl(p['carton_price']), pc, 'USD', rate), 'USD'),
      'stock_pieces': toI(p['stock_pieces']) + (orig[toI(p['id'])] ?? 0),
    };
  }

  /// يعيد حساب أسعار البنود بعملة الفاتورة وسعر الصرف الحالي انطلاقاً من سعر الدولار المُدخل
  void recalc() {
    for (var i = 0; i < items.length; i++) {
      final unit = rnd(conv(dbl(items[i]['usd_price']), 'USD', currency, rate), currency);
      items[i] = {...items[i], 'unit_price': unit, 'line_total': unit * toI(items[i]['qty'])};
    }
  }

  void setCurrency(String c) {
    if (c == currency) return;
    setState(() {
      currency = c;
      recalc();
    });
  }

  Future<void> pickCust() async {
    final c = await pickFrom(context, 'ابحث عن زبون...', (q) => DB.customers(q: q), (c) => 'الرصيد: ${moneyS(c['balance'], c['currency'])}');
    if (c == null) return;
    setState(() => cust = c);
  }

  Future<void> addItem() async {
    if (currency != 'USD' && rate <= 1) {
      toast(context, 'حدّد سعر الصرف أولاً');
      return;
    }
    final p = await pickFrom(
        context,
        'ابحث عن مادة...',
        (q) => DB.products(q: q),
        (p) => '${moneyC(p['unit_price'], p['currency'])} / قطعة  |  المتوفر: ${stockLabel(toI(p['stock_pieces']), toI(p['items_per_carton']), p['pack_unit'])}');
    if (p == null || !mounted) return;
    if (rate <= 1 && str(p['currency']) == 'SYP') {
      toast(context, 'هذه المادة مسعّرة بالليرة، حدّد سعر الصرف أولاً');
      return;
    }
    final it = await showDialog<Row_>(context: context, builder: (_) => ItemDialog(p: priced(p), invCur: currency, rate: rate));
    if (it != null) setState(() => items.add(it));
  }

  Future<void> editItem(int i) async {
    final prod = await DB.product(toI(items[i]['product_id']));
    if (prod == null) return toast(context, 'المادة محذوفة، احذف البند وأضفه من جديد');
    if (!mounted) return;
    final it = await showDialog<Row_>(context: context, builder: (_) => ItemDialog(p: priced(prod), initial: items[i], invCur: currency, rate: rate));
    if (it != null) setState(() => items[i] = it);
  }

  Future<void> save() async {
    if (cust == null) return toast(context, 'اختر الزبون أولاً');
    if (items.isEmpty) return toast(context, 'أضف مادة واحدة على الأقل');
    if ((currency != 'USD' || currency != acct) && rate <= 1) return toast(context, 'حدّد سعر الصرف من الشاشة الرئيسية أولاً');
    recalc();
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
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'تعديل فاتورة رقم ${invNo(invNumber)}' : 'فاتورة جديدة')),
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
        if (showCur) Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('عملة الفاتورة:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'SYP', label: Text('ليرة سورية')), ButtonSegment(value: 'USD', label: Text('دولار'))],
                selected: {currency},
                onSelectionChanged: (v) => setCurrency(v.first),
              ),
              const SizedBox(height: 4),
              Text(currency == 'SYP' ? 'تُدخل الأسعار بالدولار وتظهر في الفاتورة بالليرة حسب سعر الصرف.' : 'تُدخل الأسعار وتظهر بالدولار.', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              const SizedBox(height: 8),
              TextField(
                controller: rateCtl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'سعر الصرف لهذه الفاتورة: 1 دولار = ؟ ل.س', isDense: true, border: OutlineInputBorder()),
                onChanged: (v) {
                  final r = pnum(v);
                  if (r != null && r > 0) {
                    setState(() {
                      rate = r;
                      recalc();
                    });
                  }
                },
              ),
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
              subtitle: Text('${lineLabel(items[i])}\n${moneyC(items[i]['unit_price'], currency)} × ${items[i]['qty']}${currency != 'USD' ? '  (${moneyC(items[i]['usd_price'], 'USD')})' : ''}  - اضغط للتعديل'),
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
