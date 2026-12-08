import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../db.dart';
import '../main.dart';
import '../rate_dialog.dart';
import '../theme.dart';
import '../util.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SS();
}

class _SS extends State<SettingsScreen> {
  final name = TextEditingController(), phone = TextEditingController(), addr = TextEditingController(), footer = TextEditingController();

  double rate = 1;

  Future<void> loadRate() async {
    final r = await DB.rate();
    if (mounted) setState(() => rate = r);
  }

  @override
  void initState() {
    super.initState();
    loadRate();
    DB.settings().then((s) {
      name.text = s['shop_name'] ?? '';
      phone.text = s['shop_phone'] ?? '';
      addr.text = s['shop_address'] ?? '';
      footer.text = s['footer'] ?? '';
    });
  }

  Future<void> saveShop() async {
    await DB.setSetting('shop_name', name.text.trim());
    await DB.setSetting('shop_phone', phone.text.trim());
    await DB.setSetting('shop_address', addr.text.trim());
    await DB.setSetting('footer', footer.text.trim());
    if (mounted) toast(context, 'تم الحفظ');
  }

  Future<void> backup() async {
    try {
      await DB.close();
      final tmp = await getTemporaryDirectory();
      final file = 'vet_backup_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.db';
      final dst = await File(await DB.path).copy('${tmp.path}/$file');
      await Share.shareXFiles([XFile(dst.path)], text: 'نسخة احتياطية - مستودع البيطرية');
    } catch (e) {
      if (mounted) toast(context, 'فشل النسخ الاحتياطي: $e');
    }
  }

  Future<void> restore() async {
    final r = await FilePicker.platform.pickFiles();
    final path = r?.files.single.path;
    if (path == null || !mounted) return;
    if (!await confirm(context, 'سيتم استبدال كل البيانات الحالية بالنسخة المختارة. متابعة؟')) return;
    try {
      final f = File(path);
      final head = await f.openRead(0, 15).first;
      if (String.fromCharCodes(head) != 'SQLite format 3') {
        if (mounted) toast(context, 'الملف ليس نسخة احتياطية صالحة');
        return;
      }
      await DB.close();
      final target = await DB.path;
      for (final ext in ['-wal', '-shm', '-journal']) {
        final x = File('$target$ext');
        if (await x.exists()) await x.delete();
      }
      await f.copy(target);
      await DB.customers(); // تحقق من فتح القاعدة
      if (!mounted) return;
      toast(context, 'تمت الاستعادة بنجاح');
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Home()), (_) => false);
    } catch (e) {
      if (mounted) toast(context, 'فشلت الاستعادة: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الإعدادات')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('المظهر والألوان', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ValueListenableBuilder<int>(
            valueListenable: themeColor,
            builder: (_, cur, __) => Wrap(spacing: 10, runSpacing: 10, children: [
              for (final c in kPalette)
                GestureDetector(
                  onTap: () => setThemeColor(c),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: Color(c),
                    child: cur == c ? const Icon(Icons.check, color: Colors.white) : null,
                  ),
                ),
            ]),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: darkMode,
            builder: (_, d, __) => SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('الوضع الداكن'), value: d, onChanged: setDark),
          ),
          const Divider(height: 32),
          const Text('سعر الصرف', style: TextStyle(fontWeight: FontWeight.bold)),
          Card(
            child: ListTile(
              leading: const Icon(Icons.currency_exchange),
              title: Text(rate <= 1 ? 'لم يتم تحديده بعد' : '1 دولار = ${money(rate)} ل.س'),
              trailing: FilledButton.tonal(
                onPressed: () async {
                  if (await editRateDialog(context)) loadRate();
                },
                child: const Text('تعديل'),
              ),
            ),
          ),
          const Divider(height: 32),
          const Text('بيانات المحل (تظهر في ترويسة الفاتورة)', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم المحل', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: phone, decoration: const InputDecoration(labelText: 'الهاتف', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: addr, decoration: const InputDecoration(labelText: 'العنوان', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: footer, decoration: const InputDecoration(labelText: 'نص أسفل الفاتورة', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          FilledButton(onPressed: saveShop, child: const Text('حفظ بيانات المحل')),
          const Divider(height: 40),
          const Text('النسخ الاحتياطي', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(icon: const Icon(Icons.backup), label: const Text('أخذ نسخة احتياطية (حفظ / مشاركة)'), onPressed: backup),
          const SizedBox(height: 8),
          OutlinedButton.icon(icon: const Icon(Icons.restore), label: const Text('استعادة من نسخة احتياطية'), onPressed: restore),
        ]),
      );
}
