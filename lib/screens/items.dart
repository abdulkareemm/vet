import 'package:flutter/material.dart';
import '../db.dart';
import '../util.dart';
import 'import_items.dart';

class ItemsScreen extends StatefulWidget {
  const ItemsScreen({super.key});
  @override
  State<ItemsScreen> createState() => _S();
}

class _S extends State<ItemsScreen> {
  String q = '';
  String? cat;
  List<Row_> items = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await DB.products(q: q, cat: cat);
    if (mounted) setState(() => items = r);
  }

  Future<void> edit(Row_? p) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ProductForm(product: p)));
    load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المواد'), actions: [
          IconButton(
            icon: const Icon(Icons.upload_file),
            tooltip: 'استيراد من Excel',
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const ImportItems()));
              load();
            },
          ),
        ]),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => edit(null), icon: const Icon(Icons.add), label: const Text('مادة جديدة')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث عن مادة...', border: OutlineInputBorder()),
              onChanged: (v) {
                q = v;
                load();
              },
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
              for (final c in [null, ...kCats])
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: ChoiceChip(
                    label: Text(c ?? 'الكل'),
                    selected: cat == c,
                    onSelected: (_) {
                      cat = c;
                      load();
                    },
                  ),
                ),
            ]),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text('لا توجد مواد'))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final p = items[i];
                      final ipc = toI(p['items_per_carton']);
                      final stock = toI(p['stock_pieces']);
                      final low = toI(p['min_stock']) > 0 && stock <= toI(p['min_stock']);
                      return Card(
                        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        child: ListTile(
                          onTap: () => edit(p),
                          title: Text(str(p['name']), style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text('${str(p['category'])}\nقطعة: ${moneyC(p['unit_price'], p['currency'])}  |  كرتونة ($ipc): ${moneyC(p['carton_price'], p['currency'])}'),
                          isThreeLine: true,
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(stockLabel(stock, ipc), style: TextStyle(color: low ? Colors.red : null, fontWeight: FontWeight.bold)),
                            if (low) const Text('مخزون منخفض', style: TextStyle(color: Colors.red, fontSize: 11)),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      );
}

class ProductForm extends StatefulWidget {
  final Row_? product;
  const ProductForm({super.key, this.product});
  @override
  State<ProductForm> createState() => _PF();
}

class _PF extends State<ProductForm> {
  final key = GlobalKey<FormState>();
  late final name = TextEditingController(text: str(widget.product?['name']));
  late final unit = TextEditingController(text: widget.product == null ? '' : numStr(dbl(widget.product!['unit_price'])));
  late final carton = TextEditingController(text: widget.product == null ? '' : numStr(dbl(widget.product!['carton_price'])));
  late final ipc = TextEditingController(text: widget.product == null ? '1' : '${toI(widget.product!['items_per_carton'])}');
  late final stock = TextEditingController(text: widget.product == null ? '0' : '${toI(widget.product!['stock_pieces'])}');
  late final minS = TextEditingController(text: widget.product == null ? '0' : '${toI(widget.product!['min_stock'])}');
  late String cat = widget.product == null ? kCats.first : (kCats.contains(str(widget.product!['category'])) ? str(widget.product!['category']) : 'أخرى');
  bool auto = true;
  bool stockByCarton = false;
  late String cur = (widget.product == null || str(widget.product!['currency']).isEmpty) ? 'USD' : str(widget.product!['currency']);

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      auto = (dbl(p['unit_price']) * toI(p['items_per_carton']) - dbl(p['carton_price'])).abs() < 0.001;
    }
  }

  void recalc() {
    if (!auto) return;
    final u = pnum(unit.text) ?? 0;
    final n = (pnum(ipc.text) ?? 1).toInt();
    carton.text = numStr(u * n);
  }

  Future<void> submit() async {
    if (!key.currentState!.validate()) return;
    final n = (pnum(ipc.text) ?? 1).toInt();
    final s = (pnum(stock.text) ?? 0).toInt();
    await DB.save('products', {
      'id': widget.product?['id'],
      'name': name.text.trim(),
      'category': cat,
      'currency': cur,
      'unit_price': pnum(unit.text) ?? 0,
      'carton_price': pnum(carton.text) ?? 0,
      'items_per_carton': n,
      'stock_pieces': stockByCarton ? s * n : s,
      'min_stock': (pnum(minS.text) ?? 0).toInt(),
    });
    if (mounted) Navigator.pop(context);
  }

  String? req(String? v) => (v == null || v.trim().isEmpty) ? 'مطلوب' : null;
  String? numReq(String? v) => pnum(v ?? '') == null ? 'أدخل رقماً صحيحاً' : null;

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    return Scaffold(
      appBar: AppBar(title: Text(p == null ? 'مادة جديدة' : 'تعديل مادة'), actions: [
        if (p != null)
          IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirm(context, 'حذف هذه المادة؟ (الفواتير القديمة تبقى محفوظة)')) {
                  await DB.deleteProduct(toI(p['id']));
                  if (context.mounted) Navigator.pop(context);
                }
              }),
      ]),
      body: Form(
        key: key,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(controller: name, decoration: const InputDecoration(labelText: 'اسم المادة', border: OutlineInputBorder()), validator: req),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: cat,
            decoration: const InputDecoration(labelText: 'التصنيف', border: OutlineInputBorder()),
            items: [for (final c in kCats) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (v) => setState(() => cat = v!),
          ),
          const SizedBox(height: 12),
          const Text('عملة تسعير المادة'),
          SegmentedButton<String>(
            segments: [for (final k in kCurs) ButtonSegment(value: k, label: Text(curName(k)))],
            selected: {cur},
            onSelectionChanged: (v) => setState(() => cur = v.first),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: ipc,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'عدد العناصر داخل الكرتونة', border: OutlineInputBorder()),
            validator: (v) => (pnum(v ?? '') ?? 0) < 1 ? 'أدخل رقماً ≥ 1' : null,
            onChanged: (_) => setState(recalc),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: unit,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'سعر القطعة', border: OutlineInputBorder()),
            validator: numReq,
            onChanged: (_) => setState(recalc),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('حساب سعر الكرتونة تلقائياً (سعر القطعة × العدد)'),
            value: auto,
            onChanged: (v) => setState(() {
              auto = v;
              recalc();
            }),
          ),
          TextFormField(
            controller: carton,
            enabled: !auto,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'سعر الكرتونة', border: OutlineInputBorder()),
            validator: numReq,
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextFormField(
                controller: stock,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'الكمية في المخزون', border: OutlineInputBorder()),
                validator: numReq,
              ),
            ),
            const SizedBox(width: 8),
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: false, label: Text('قطعة')), ButtonSegment(value: true, label: Text('كرتونة'))],
              selected: {stockByCarton},
              onSelectionChanged: (s) => setState(() => stockByCarton = s.first),
            ),
          ]),
          if (p != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('الحقل أعلاه يستبدل الكمية الحالية بالقيمة الجديدة.', style: TextStyle(color: Colors.grey.shade600, fontSize: 12))),
          const SizedBox(height: 12),
          TextFormField(
            controller: minS,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'حد التنبيه (بالقطع) - 0 لتعطيله', border: OutlineInputBorder()),
            validator: numReq,
          ),
          const SizedBox(height: 20),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)), onPressed: submit, child: const Text('حفظ')),
        ]),
      ),
    );
  }
}
