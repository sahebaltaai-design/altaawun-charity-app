import 'native_donor_details.dart';
import 'package:http/http.dart' as http;
import 'offline_public_image.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'native_account_cart_api.dart';
import 'cart_reconciliation.dart';
import 'native_cart_api.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local sponsorship intentions, not confirmed orders or payments.
class LocalSponsorship {
  final int productId;
  final String name;
  final int monthlyCents;
  final int months;
  const LocalSponsorship(this.productId, this.name, this.monthlyCents, this.months);
  int get totalCents => monthlyCents * months;
  Map<String, dynamic> toJson() => {
    'id': productId, 'name': name, 'monthlyCents': monthlyCents, 'months': months,
  };
  factory LocalSponsorship.fromJson(Map<String, dynamic> j) =>
      LocalSponsorship(j['id'] as int, j['name'] as String,
          j['monthlyCents'] as int, j['months'] as int);
}

Future<void> requireGuestPreview() async {
  final token = await const FlutterSecureStorage().read(key: 'altaawun_token');
  if (token != null && token.isNotEmpty) {
    throw StateError('Account cart not linked');
  }
}

/// Persists a sponsorship intention without creating a server order.
Future<void> saveLocalSponsorship(LocalSponsorship item) async {
  await requireGuestPreview();
  if (item.productId <= 0 || item.monthlyCents < 0 || item.months < 1 || item.months > 120) {
    throw ArgumentError('Invalid sponsorship');
  }
  final prefs = await SharedPreferences.getInstance();
  const key = 'altaawun_local_sponsorship_intentions_v1';
  final raw = prefs.getString(key);
  final rows = raw == null ? <dynamic>[] : jsonDecode(raw) as List;
  final items = rows.map((e) => LocalSponsorship.fromJson(
      Map<String, dynamic>.from(e as Map))).toList();
  final index = items.indexWhere((e) => e.productId == item.productId);
  if (index < 0) {
    items.add(item);
  } else {
    items[index] = item;
  }
  if (!await prefs.setString(key, jsonEncode(items.map((e) => e.toJson()).toList()))) {
    throw StateError('Local save failed');
  }
}

class NativeSponsorshipCart extends StatefulWidget {
  const NativeSponsorshipCart({super.key});
  @override
  State<NativeSponsorshipCart> createState() => _NativeSponsorshipCartState();
}

class _NativeSponsorshipCartState extends State<NativeSponsorshipCart> with WidgetsBindingObserver {
  static const storageKey = 'altaawun_local_sponsorship_intentions_v1';
  static const durations = [1, 3, 6, 12];
  List<LocalSponsorship> items = [];
  List<dynamic>? accountRows;
  bool offlineSnapshot = false;
  bool loading = true;
  bool saving = false;
  String? error;
  final _api = NativeCartApi();
  bool checking = false;
  String? serverStatus;
  Future<void> _syncGuestPreview() async {
    if (checking || saving || items.isEmpty) return;
    setState(() { checking = true; serverStatus = null; });
    final pending = List<LocalSponsorship>.of(items);
    try {
      for (final item in pending) {
        final cart = await _api.fetchCart();
        final match = classifySponsorship(item.productId, item.months, cart['items'] as List);
        if (match == CartMatch.conflict) {
          throw StateError('Conflict');
        }
        if (match == CartMatch.missing) {
          final updated = await _api.addItem(item.productId, item.months);
          if (classifySponsorship(item.productId, item.months, updated['items'] as List) != CartMatch.matching) {
            throw StateError('Unconfirmed addition');
          }
        }
      }
      if (mounted) setState(() => serverStatus = 'تمت مطابقة المساهمات مع سلة الضيف التجريبية. بقيت النسخة المحلية محفوظة ولم يتم الدفع.');
    } catch (_) {
      if (mounted) setState(() => serverStatus = 'توقفت المزامنة. قد تكون بعض الإضافات وصلت للخادم. افحص السلة قبل المتابعة.');
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }
  Future<void> _checkServer() async {
    if (checking || saving) return;
    setState(() { checking = true; serverStatus = null; });
    try {
      final cart = await _api.fetchCart();
      final rows = cart['items'] as List;
      var matching = 0;
      var missing = 0;
      var conflicts = 0;
      for (final item in items) {
        final match = classifySponsorship(item.productId, item.months, rows);
        if (match == CartMatch.matching) {
          matching++;
        } else if (match == CartMatch.missing) {
          missing++;
        } else {
          conflicts++;
        }
      }
      if (mounted) setState(() => serverStatus =
        'مطابقة السلة التجريبية: $matching مطابقة، $missing غير موجودة، $conflicts تحتاج مراجعة. لم تُنقل أو تُحذف أي مساهمة.');
    } catch (_) {
      if (mounted) setState(() => serverStatus = 'تعذر الاتصال بالخادم. المساهمات المحلية محفوظة.');
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !loading && !saving && !checking) {
      _load();
    }
  }
  Future<void> _diagnoseSession() async {
    if (checking) return;
    setState(() { checking = true; serverStatus = null; });
    try {
      const storage = FlutterSecureStorage();
      final token = await storage.read(key: 'altaawun_token');
      if (token == null || token.isEmpty) throw StateError('Login required');
      final response = await http.get(
        Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun-native/v1/session-test'),
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 15));
      if (await storage.read(key: 'altaawun_token') != token || response.statusCode != 200) {
        throw StateError('Session test unavailable');
      }
      final data = jsonDecode(response.body);
      if (mounted) setState(() => serverStatus =
        'المصادقة: ${data['authenticated']} | الجلسة: ${data['session_initialized']} | السلة: ${data['cart_initialized']} | التطابق: ${data['session_matches_account']}');
    } catch (_) {
      if (mounted) setState(() => serverStatus = 'تعذر اختبار الجلسة');
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }
  Future<void> _load() async {
    if (!mounted) return;
    setState(() { loading = true; error = null; accountRows = null; items = []; });
    try {
      final token = await const FlutterSecureStorage().read(key: 'altaawun_token');
      if (token != null && token.isNotEmpty) {
        final cart = await NativeAccountCartApi().readCart();
        if (mounted) setState(() { accountRows = cart['items'] as List; offlineSnapshot = cart['offline_snapshot'] == true; loading = false; });
        return;
      }
      await requireGuestPreview();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      final decoded = raw == null ? <dynamic>[] : jsonDecode(raw) as List;
      final loaded = decoded.map((e) => LocalSponsorship.fromJson(
          Map<String, dynamic>.from(e as Map))).toList();
      if (!mounted) return;
      setState(() { items = loaded; loading = false; });
    } catch (_) {
      if (mounted) setState(() { loading = false; error = 'السلة التجريبية متاحة للضيف فقط، أو تعذر قراءة البيانات المحفوظة'; });
    }
  }
  Future<void> _save(List<LocalSponsorship> next) async {
    if (saving || error != null) return;
    setState(() => saving = true);
    try {
      await requireGuestPreview();
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(storageKey, jsonEncode(next.map((e) => e.toJson()).toList()))) {
        throw StateError('Local save failed');
      }
      if (mounted) setState(() => items = next);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حفظ التعديل')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
  String money(int cents) => '\$${(cents / 100).toStringAsFixed(2)}';
  @override
  Widget build(BuildContext context) {
    final total = items.fold<int>(0, (sum, item) => sum + item.totalCents);
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      appBar: AppBar(title: Text('بيت التكافل (${accountRows?.length ?? items.length})')),
      body: loading ? const Center(child: CircularProgressIndicator())
        : error != null ? Center(child: Text(error!))
        : accountRows != null ? ListView(padding: const EdgeInsets.all(16), children: [
          Text(offlineSnapshot ? 'دون اتصال — آخر نسخة محفوظة، الأسعار والتوفر غير مؤكدين' : 'سلة الحساب المحفوظة على الخادم — معاينة للقراءة فقط'),
          Text('عدد المساهمات: ${accountRows!.length}'),
          OutlinedButton(onPressed: checking ? null : _diagnoseSession, child: const Text('اختبار جلسة الحساب')),
          if (serverStatus != null) Text(serverStatus!),
          OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('تحديث السلة')),
          for (final row in accountRows!) if (row is Map)
            Card(child: ListTile(
              leading: (row['image'] ?? '').toString().startsWith('https://www.aytamaliraq.com/')
                || (row['image'] ?? '').toString().startsWith('https://aytamaliraq.com/')
                ? OfflinePublicImage(row['image'].toString(), width: 56, height: 56,
                    fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.volunteer_activism_outlined))
                : const Icon(Icons.volunteer_activism_outlined),
              title: Text((row['name'] ?? '').toString().isEmpty
                ? 'المنتج: ${row['product_id']}' : row['name'].toString()),
              subtitle: Text('الكمية: ${row['quantity']}\n'
                'سعر الوحدة: ${row['unit_price'] ?? 'غير متاح'} ${row['currency'] ?? ''}\n'
                '${row['available'] == true ? 'متوفر' : 'يحتاج إلى التحقق من التوفر'}'),
            )),
        ])
        : ListView(padding: const EdgeInsets.all(16), children: [
          const Text('المساهمات المحفوظة على الجهاز — لم يتم الدفع'),
          if (items.isEmpty) const Padding(padding: EdgeInsets.all(24),
            child: Text('لا توجد مساهمات محلية')),
          for (var i = 0; i < items.length; i++) Card(child: Padding(
            padding: const EdgeInsets.all(12), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Icon(Icons.volunteer_activism_outlined, color: Color(0xFF075C39), size: 36),
                  const SizedBox(width: 12),
                  Expanded(child: Text(items[i].name, style: const TextStyle(fontWeight: FontWeight.bold))),
                ]),
                Text('سعر الشهر: ${money(items[i].monthlyCents)}'),
                DropdownButton<int>(
                  value: durations.contains(items[i].months) ? items[i].months : null,
                  hint: Text('${items[i].months} شهر'),
                  items: durations.map((m) => DropdownMenuItem(value: m, child: Text('$m شهر'))).toList(),
                  onChanged: saving || checking ? null : (m) {
                    if (m == null) return;
                    final old = items[i];
                    final next = [...items];
                    next[i] = LocalSponsorship(old.productId, old.name, old.monthlyCents, m);
                    _save(next);
                  }),
                Text('الإجمالي: ${money(items[i].totalCents)}'),
                TextButton.icon(onPressed: saving || checking ? null : () {
                  final next = [...items]..removeAt(i);
                  _save(next);
                }, icon: const Icon(Icons.delete_outline), label: const Text('حذف')),
              ]))),
          Text('الإجمالي التقديري: ${money(total)}'),
          const Text('يجب التحقق من الأسعار والتوفر عبر الخادم قبل الدفع.'),
          OutlinedButton.icon(onPressed: checking || saving ? null : _checkServer,
            icon: const Icon(Icons.sync), label: Text(checking ? 'جارٍ الاتصال...' : 'اختبار الاتصال بالسلة')),
          OutlinedButton(onPressed: checking || saving || items.isEmpty ? null : _syncGuestPreview,
            child: const Text('مزامنة تجريبية مع سلة الضيف')),
          if (serverStatus != null) Text(serverStatus!),
          FilledButton(onPressed: checking || saving || items.isEmpty ? null : () async {
            final draft = await Navigator.of(context).push<Map<String, String>>(
              MaterialPageRoute(builder: (_) => const NativeDonorDetails()));
            if (draft != null && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('تم التحقق من المعلومات محلياً فقط. ربط الدفع لم يكتمل.')));
            }
          }, child: const Text('معاينة معلومات المتبرع')),
        ]),
    ));
  }
}
