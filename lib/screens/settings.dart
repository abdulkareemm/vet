import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../backup.dart';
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
  bool busy = false;
  int pdfColor = 0xFF009688;
  String pdfFont = 'amiri';
  final accName = TextEditingController(), accPhone = TextEditingController();
  int accHour = 20;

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
      accName.text = s['acc_name'] ?? '';
      accPhone.text = s['acc_phone'] ?? '';
      if (mounted) setState(() {
        accHour = int.tryParse(s['acc_hour'] ?? '') ?? 20;
        pdfColor = int.tryParse(s['pdf_color'] ?? '') ?? 0xFF009688;
        pdfFont = s['pdf_font'] ?? 'amiri';
      });
    });
  }

  Future<void> saveShop() async {
    await DB.setSetting('shop_name', name.text.trim());
    await DB.setSetting('shop_phone', phone.text.trim());
    await DB.setSetting('shop_address', addr.text.trim());
    await DB.setSetting('footer', footer.text.trim());
    if (mounted) toast(context, 'تم الحفظ');
  }

  String get fileName => 'vet_backup_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.json';

  Future<void> backupSave() async {
    setState(() => busy = true);
    try {
      final bytes = await Backup.create();
      final path = await FilePicker.platform.saveFile(dialogTitle: 'اختر مكان حفظ النسخة', fileName: fileName, bytes: bytes);
      if (mounted) toast(context, path == null ? 'تم الإلغاء' : 'تم حفظ النسخة الاحتياطية');
    } catch (e) {
      if (mounted) toast(context, 'تعذّر الحفظ المباشر، استخدم زر المشاركة. ($e)');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> backupShare() async {
    setState(() => busy = true);
    try {
      final bytes = await Backup.create();
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/$fileName');
      await f.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(f.path, mimeType: 'application/json')], text: 'نسخة احتياطية - مستودع البيطرية');
    } catch (e) {
      if (mounted) toast(context, 'فشلت المشاركة: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> restore() async {
    final r = await FilePicker.platform.pickFiles(withData: true);
    if (r == null || r.files.isEmpty || !mounted) return;
    final pf = r.files.single;
    Uint8List? bytes = pf.bytes;
    if (bytes == null && pf.path != null) bytes = await File(pf.path!).readAsBytes();
    if (bytes == null) return toast(context, 'تعذّر قراءة الملف');
    if (!mounted) return;
    if (!await confirm(context, 'سيتم استبدال كل البيانات الحالية بمحتوى النسخة المختارة. متابعة؟')) return;
    setState(() => busy = true);
    try {
      final msg = await Backup.restore(bytes);
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(content: Text(msg), actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))]),
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const Home()), (_) => false);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(title: const Text('فشلت الاستعادة'), content: SelectableText('$e'), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))]),
        );
      }
    }
    if (mounted) setState(() => busy = false);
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
                  child: CircleAvatar(radius: 22, backgroundColor: Color(c), child: cur == c ? const Icon(Icons.check, color: Colors.white) : null),
                ),
            ]),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: darkMode,
            builder: (_, d, __) => SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('الوضع الداكن'), value: d, onChanged: setDark),
          ),
          const Divider(height: 32),
          const Text('تصميم فاتورة PDF', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('لون الفاتورة'),
          const SizedBox(height: 6),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final c in kPalette)
              GestureDetector(
                onTap: () async {
                  setState(() => pdfColor = c);
                  await DB.setSetting('pdf_color', c.toString());
                },
                child: CircleAvatar(radius: 20, backgroundColor: Color(c), child: pdfColor == c ? const Icon(Icons.check, color: Colors.white) : null),
              ),
          ]),
          const SizedBox(height: 12),
          const Text('الخط'),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'amiri', label: Text('أميري')),
              ButtonSegment(value: 'tajawal', label: Text('تجوال')),
              ButtonSegment(value: 'almarai', label: Text('المراعي')),
            ],
            selected: {pdfFont},
            onSelectionChanged: (v) async {
              setState(() => pdfFont = v.first);
              await DB.setSetting('pdf_font', v.first);
            },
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
          const Text('المحاسب (إرسال التقرير اليومي عبر واتساب)', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(controller: accName, decoration: const InputDecoration(labelText: 'اسم المحاسب', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: accPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'رقم واتساب المحاسب (مثال: 0933123456)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: accHour,
            decoration: const InputDecoration(labelText: 'وقت التذكير اليومي', border: OutlineInputBorder()),
            items: [for (var h = 14; h <= 23; h++) DropdownMenuItem(value: h, child: Text('الساعة $h:00'))],
            onChanged: (v) => setState(() => accHour = v ?? 20),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () async {
              await DB.setSetting('acc_name', accName.text.trim());
              await DB.setSetting('acc_phone', accPhone.text.trim());
              await DB.setSetting('acc_hour', '$accHour');
              if (mounted) toast(context, 'تم حفظ بيانات المحاسب');
            },
            child: const Text('حفظ بيانات المحاسب'),
          ),
          const Divider(height: 40),
          const Text('النسخ الاحتياطي', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          FilledButton.icon(icon: const Icon(Icons.save_alt), label: const Text('حفظ نسخة احتياطية في الهاتف'), onPressed: busy ? null : backupSave),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(icon: const Icon(Icons.share), label: const Text('مشاركة نسخة (واتساب / Drive)'), onPressed: busy ? null : backupShare),
          const SizedBox(height: 8),
          OutlinedButton.icon(icon: const Icon(Icons.restore), label: const Text('استعادة من نسخة احتياطية'), onPressed: busy ? null : restore),
          const SizedBox(height: 6),
          Text('تقبل الاستعادة ملفات النسخ الجديدة (json) وملفات النسخ القديمة (db).', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        ]),
      );
}
