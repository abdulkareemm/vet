import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';
import 'util.dart';

class DB {
  static Database? _db;
  static Future<String> get path async => p.join(await getDatabasesPath(), 'vet_warehouse.db');
  static Future<Database> get db async => _db ??= await _open();

  static Future<Database> _open() async {
    return openDatabase(await path, version: 1, onCreate: (d, v) async {
      await d.execute('''CREATE TABLE products(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, category TEXT,
        unit_price REAL NOT NULL DEFAULT 0, carton_price REAL NOT NULL DEFAULT 0,
        items_per_carton INTEGER NOT NULL DEFAULT 1, stock_pieces INTEGER NOT NULL DEFAULT 0,
        min_stock INTEGER NOT NULL DEFAULT 0)''');
      await d.execute('''CREATE TABLE customers(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT, address TEXT,
        opening_balance REAL NOT NULL DEFAULT 0)''');
      await d.execute('''CREATE TABLE invoices(
        id INTEGER PRIMARY KEY AUTOINCREMENT, number INTEGER NOT NULL, customer_id INTEGER NOT NULL,
        date TEXT NOT NULL, total REAL NOT NULL, note TEXT)''');
      await d.execute('''CREATE TABLE invoice_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT, invoice_id INTEGER NOT NULL, product_id INTEGER,
        product_name TEXT, input_unit TEXT, qty INTEGER, items_per_carton INTEGER,
        total_pieces INTEGER, unit_price REAL, line_total REAL)''');
      await d.execute('''CREATE TABLE payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT, customer_id INTEGER NOT NULL, date TEXT NOT NULL,
        amount REAL NOT NULL, method TEXT, note TEXT)''');
      await d.execute('CREATE TABLE settings(k TEXT PRIMARY KEY, v TEXT)');
    });
  }

  static Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  // ---------- عام ----------
  static Future<int> save(String table, Row_ m) async {
    final d = await db;
    final data = Map<String, Object?>.from(m);
    final id = data.remove('id');
    if (id == null) return d.insert(table, data);
    await d.update(table, data, where: 'id=?', whereArgs: [id]);
    return id as int;
  }

  // ---------- المواد ----------
  static Future<List<Row_>> products({String q = '', String? cat}) async {
    final d = await db;
    final w = <String>[];
    final a = <Object?>[];
    if (q.isNotEmpty) {
      w.add('name LIKE ?');
      a.add('%$q%');
    }
    if (cat != null) {
      w.add('category = ?');
      a.add(cat);
    }
    return d.query('products', where: w.isEmpty ? null : w.join(' AND '), whereArgs: a, orderBy: 'name');
  }

  static Future<void> deleteProduct(int id) async =>
      (await db).delete('products', where: 'id=?', whereArgs: [id]);

  static Future<List<Row_>> lowStock() async => (await db).query('products',
      where: 'min_stock > 0 AND stock_pieces <= min_stock', orderBy: 'stock_pieces');

  // ---------- الزبائن ----------
  static const _balSql = '''c.opening_balance
      + IFNULL((SELECT SUM(total) FROM invoices WHERE customer_id=c.id),0)
      - IFNULL((SELECT SUM(amount) FROM payments WHERE customer_id=c.id),0)''';

  static Future<List<Row_>> customers({String q = ''}) async => (await db).rawQuery(
      'SELECT c.*, ($_balSql) AS balance FROM customers c WHERE c.name LIKE ? OR c.phone LIKE ? ORDER BY c.name',
      ['%$q%', '%$q%']);

  static Future<Row_> customer(int id) async =>
      ((await (await db).rawQuery('SELECT c.*, ($_balSql) AS balance FROM customers c WHERE c.id=?', [id])).first);

  /// يرجع false إذا كان للزبون حركات
  static Future<bool> deleteCustomer(int id) async {
    final d = await db;
    final n = Sqflite.firstIntValue(await d.rawQuery(
            'SELECT (SELECT COUNT(*) FROM invoices WHERE customer_id=?) + (SELECT COUNT(*) FROM payments WHERE customer_id=?)',
            [id, id])) ??
        0;
    if (n > 0) return false;
    await d.delete('customers', where: 'id=?', whereArgs: [id]);
    return true;
  }

  static Future<void> addPayment(int cid, double amount, String method, String note, DateTime date) async =>
      (await db).insert('payments', {
        'customer_id': cid,
        'date': date.toIso8601String(),
        'amount': amount,
        'method': method,
        'note': note
      });

  static Future<void> deletePayment(int id) async =>
      (await db).delete('payments', where: 'id=?', whereArgs: [id]);

  /// كشف الحساب: أول سطر = الرصيد الافتتاحي ثم الحركات مع الرصيد بعد كل حركة
  static Future<List<Row_>> statement(int cid) async {
    final d = await db;
    final c = (await d.query('customers', where: 'id=?', whereArgs: [cid])).first;
    final inv = await d.query('invoices', where: 'customer_id=?', whereArgs: [cid]);
    final pay = await d.query('payments', where: 'customer_id=?', whereArgs: [cid]);
    final rows = <Row_>[];
    for (final i in inv) {
      rows.add({'date': i['date'], 'type': 'invoice', 'desc': 'فاتورة رقم ${i['number']}', 'debit': dbl(i['total']), 'credit': 0.0, 'ref': i['id']});
    }
    for (final x in pay) {
      final note = str(x['note']).isEmpty ? '' : ' - ${x['note']}';
      rows.add({'date': x['date'], 'type': 'payment', 'desc': 'دفعة (${x['method']})$note', 'debit': 0.0, 'credit': dbl(x['amount']), 'ref': x['id']});
    }
    rows.sort((a, b) {
      final c1 = str(a['date']).compareTo(str(b['date']));
      return c1 != 0 ? c1 : toI(a['ref']).compareTo(toI(b['ref']));
    });
    var run = dbl(c['opening_balance']);
    final out = <Row_>[
      {'date': '', 'type': 'opening', 'desc': 'الرصيد الافتتاحي', 'debit': 0.0, 'credit': 0.0, 'balance': run, 'ref': 0}
    ];
    for (final r in rows) {
      run += dbl(r['debit']) - dbl(r['credit']);
      r['balance'] = run;
      out.add(r);
    }
    return out;
  }

  // ---------- الفواتير ----------
  static Future<List<Row_>> invoices({String q = '', List<int>? ids}) async {
    final d = await db;
    if (ids != null) {
      return d.rawQuery(
          'SELECT i.*, c.name AS customer_name FROM invoices i JOIN customers c ON c.id=i.customer_id WHERE i.id IN (${ids.join(',')}) ORDER BY i.number');
    }
    return d.rawQuery(
        'SELECT i.*, c.name AS customer_name FROM invoices i JOIN customers c ON c.id=i.customer_id '
        'WHERE c.name LIKE ? OR CAST(i.number AS TEXT) LIKE ? ORDER BY i.id DESC',
        ['%$q%', '%$q%']);
  }

  static Future<Map<String, Object?>> invoiceFull(int id) async {
    final d = await db;
    final inv = (await d.query('invoices', where: 'id=?', whereArgs: [id])).first;
    final cust = (await d.query('customers', where: 'id=?', whereArgs: [inv['customer_id']])).first;
    final items = await d.query('invoice_items', where: 'invoice_id=?', whereArgs: [id], orderBy: 'id');
    return {'invoice': inv, 'customer': cust, 'items': items};
  }

  static Future<int> saveInvoice(int cid, String note, List<Row_> items) async {
    final d = await db;
    return d.transaction((t) async {
      final next = (Sqflite.firstIntValue(await t.rawQuery('SELECT MAX(number) FROM invoices')) ?? 0) + 1;
      final total = items.fold<double>(0, (s, e) => s + dbl(e['line_total']));
      final id = await t.insert('invoices', {
        'number': next,
        'customer_id': cid,
        'date': DateTime.now().toIso8601String(),
        'total': total,
        'note': note
      });
      for (final it in items) {
        await t.insert('invoice_items', {...it, 'invoice_id': id});
        await t.rawUpdate('UPDATE products SET stock_pieces = stock_pieces - ? WHERE id=?',
            [toI(it['total_pieces']), it['product_id']]);
      }
      return id;
    });
  }

  static Future<void> deleteInvoice(int id) async {
    final d = await db;
    await d.transaction((t) async {
      final items = await t.query('invoice_items', where: 'invoice_id=?', whereArgs: [id]);
      for (final it in items) {
        await t.rawUpdate('UPDATE products SET stock_pieces = stock_pieces + ? WHERE id=?',
            [toI(it['total_pieces']), it['product_id']]);
      }
      await t.delete('invoice_items', where: 'invoice_id=?', whereArgs: [id]);
      await t.delete('invoices', where: 'id=?', whereArgs: [id]);
    });
  }

  // ---------- إحصائيات وإعدادات ----------
  static Future<Map<String, double>> stats() async {
    final d = await db;
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final r = await d.rawQuery('SELECT IFNULL(SUM(total),0) AS t FROM invoices WHERE date LIKE ?', ['$today%']);
    final custs = await customers();
    final debts = custs.fold<double>(0, (s, c) => dbl(c['balance']) > 0 ? s + dbl(c['balance']) : s);
    return {'today': dbl(r.first['t']), 'debts': debts};
  }

  static Future<Map<String, String>> settings() async {
    final r = await (await db).query('settings');
    return {for (final e in r) str(e['k']): str(e['v'])};
  }

  static Future<void> setSetting(String k, String v) async =>
      (await db).insert('settings', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);
}
