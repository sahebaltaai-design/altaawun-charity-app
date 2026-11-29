import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Reads the actual WordPress Quick Donation v1.3.1 configuration.
/// All money amounts and USD conversion are revalidated by WordPress.
class AltaawunQuickDonation extends StatefulWidget {
  final ValueChanged<String> onCheckoutUrl;

  const AltaawunQuickDonation({super.key, required this.onCheckoutUrl});

  @override
  State<AltaawunQuickDonation> createState() => _AltaawunQuickDonationState();
}

class _AltaawunQuickDonationState extends State<AltaawunQuickDonation> {
  static final Uri _endpoint = Uri.https(
    'www.aytamaliraq.com', '/wp-json/altaawun/v1/quick-donation');
  static const Color _green = Color(0xFF00642D);
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _notes = TextEditingController();

  Timer? _categoryTimer;
  bool _refreshing = false;
  bool _loading = true;
  bool _sending = false;
  bool _enabled = false;
  bool _checkoutReady = false;
  bool _usdAvailable = false;
  String _currency = 'IQD';
  String? _category;
  String? _payment;
  String? _error;
  int _minAmount = 1000;
  int _maxAmount = 10000000;
  int _usdMaximum = 0;
  double _usdRate = 0;
  String _rateSource = '';
  int _usdRateUpdatedAt = 0;

  // WordPress supplies the timestamp of the last accepted exchange rate as
  // Unix seconds. Baghdad observes UTC+03:00 year-round; do not display the
  // device clock or last API fetch time as if they were rate updates.
  String? get _rateUpdatedInBaghdad {
    if (_usdRateUpdatedAt <= 0) return null;
    final date = DateTime.fromMillisecondsSinceEpoch(
      _usdRateUpdatedAt * 1000, isUtc: true,
    ).add(const Duration(hours: 3));
    final d = (int n) => n.toString().padLeft(2, '0');
    return '${date.year}/${d(date.month)}/${d(date.day)} — '
        '${d(date.hour)}:${d(date.minute)} (بتوقيت العراق)';
  }
  final Map<String, String> _categories = {};
  final Map<String, String> _methods = {};
  List<int> _iqdAmounts = const [5000, 10000, 25000, 50000, 100000];
  List<int> _usdAmounts = const [5, 10, 25, 50, 100];

  @override
  void initState() {
    super.initState();
    _refresh();
    _categoryTimer = Timer.periodic(const Duration(seconds: 60), (_) => _refresh(background: true));
  }

  @override
  void dispose() {
    _categoryTimer?.cancel();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  int _int(dynamic value, [int fallback = 0]) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? fallback;

  Future<void> _refresh({bool background = false}) async {
    if (_refreshing || !mounted) return;
    _refreshing = true;
    if (!background && mounted) setState(() { _loading = true; _error = null; });
    try {
      final response = await http.get(_endpoint,
        headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('خدمة التبرع السريع غير متاحة من الموقع حاليًا.');
      }
      final raw = jsonDecode(utf8.decode(response.bodyBytes));
      if (raw is! Map) throw Exception('استجابة إعدادات التبرع غير صالحة.');
      final categories = <String, String>{};
      for (final item in (raw['categories'] as List? ?? const [])) {
        if (item is Map) {
          final id = (item['id'] ?? '').toString();
          final name = (item['name'] ?? '').toString();
          if (id.isNotEmpty && name.isNotEmpty) categories[id] = name;
      for (final item in (raw['payment_methods'] as List? ?? const [])) {
        if (item is Map) {
          final id = (item['id'] ?? '').toString();
          final name = (item['name'] ?? '').toString();
          if (id.isNotEmpty && name.isNotEmpty) methods[id] = name;
        }
      }
      methods.putIfAbsent('preview_zaincash', () => 'ZainCash — زين كاش');
      methods.putIfAbsent('preview_qicard', () => 'QiCard — كي كارد');
      final usdRate = raw['usd_to_iqd_rate'] is num
          ? (raw['usd_to_iqd_rate'] as num).toDouble() : 0.0;
      final usdAvailable = raw['usd_available'] == true && usdRate > 0;
      final iqd = (raw['amounts'] as List? ?? const [])
          .map((value) => _int(value)).where((value) => value > 0).toList();
      final usd = (raw['usd_amounts'] as List? ?? const [])
          .map((value) => _int(value)).where((value) => value > 0).toList();

      if (!mounted) return;
      setState(() {
        _enabled = raw['enabled'] == true;
        _checkoutReady = raw['checkout_ready'] == true;
        _categories..clear()..addAll(categories);
        _methods..clear()..addAll(methods);
        _category = categories.containsKey(_category) ? _category
            : (categories.isNotEmpty ? categories.keys.first : null);
        _payment = methods.containsKey(_payment) ? _payment
            : (methods.isNotEmpty ? methods.keys.first : null);
        _minAmount = _int(raw['min_amount'], 1000);
        _maxAmount = _int(raw['max_amount'], 10000000);
        _usdMaximum = _int(raw['usd_max_amount']);
        _usdAvailable = usdAvailable;
        _usdRate = usdRate;
        _rateSource = (raw['usd_rate_source'] ?? '').toString();
        _usdRateUpdatedAt = _int(raw['usd_rate_updated_at']);
        if (!usdAvailable && _currency == 'USD') _currency = 'IQD';
        if (iqd.isNotEmpty) _iqdAmounts = iqd;
        if (usd.isNotEmpty) _usdAmounts = usd;
        if (!background || _amount.text.isEmpty) _amount.text = (_currency == 'IQD' ? _iqdAmounts : _usdAmounts).first.toString();
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
        _enabled = false;
      });
    } finally {
      _refreshing = false;
    }
  }

  void _chooseCurrency(String currency) {
    if (currency == 'USD' && !_usdAvailable) return;
    setState(() {
      _currency = currency;
      _amount.text = (currency == 'USD' ? _usdAmounts : _iqdAmounts).first.toString();
      _error = null;
    });
  }

  Future<void> _prepare() async {
    if (_sending || !_enabled) return;
    final amount = int.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0 || _category == null || _payment == null) {
      setState(() => _error = 'اختر التصنيف وطريقة الدفع وأدخل مبلغًا صحيحًا.');
      return;
    }
    final expectedIqd = _currency == 'USD' ? (amount * _usdRate).round() : amount;
    if ((_currency == 'USD' && (!_usdAvailable || amount > _usdMaximum)) ||
        expectedIqd < _minAmount || expectedIqd > _maxAmount) {
      setState(() => _error = 'المبلغ خارج الحدود المعتمدة للتبرع.');
      return;
    }

    setState(() => _error = null);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مراجعة التبرع'),
        content: Text('وجهة التبرع: ${_categories[_category]}\n'
            'المبلغ: $amount $_currency\n'
            'طريقة الدفع: ${_methods[_payment]}\n\n'
            'خدمة الدفع الإلكتروني قيد التفعيل. لم يتم خصم أي مبلغ أو إنشاء طلب.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(),
            child: const Text('حسنًا')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final values = _currency == 'IQD' ? _iqdAmounts : _usdAmounts;
    final amount = int.tryParse(_amount.text.trim()) ?? 0;
    final equivalent = (amount * _usdRate).round();
    final symbol = _currency == 'IQD' ? 'د.ع' : 'USD';
    return Card(
      margin: EdgeInsets.zero,
      color: const Color(0xFFF8F7F1),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('التبرع السريع', style: TextStyle(
            color: _green, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('اختر العملة والمبلغ والتصنيف، ثم أكمل الدفع داخل تطبيق الجمعية.'),
          if (_loading) const Padding(
            padding: EdgeInsets.all(22), child: Center(child: CircularProgressIndicator())),
          if (_error != null) Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(_error!, style: const TextStyle(color: Colors.red))),
          if (!_loading && _error != null)
            OutlinedButton.icon(onPressed: _refresh,
              icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
          if (!_loading && !_enabled)
            const Padding(padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('خدمة التبرع السريع غير مفعّلة حاليًا. يمكن للمسؤول تفعيلها من إعدادات التبرع السريع في WordPress.')),
          if (!_loading && _enabled) ...[
            const SizedBox(height: 16),
            const Text('عملة التبرع', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 9, children: [
              ChoiceChip(label: const Text('الدينار العراقي (IQD)'),
                selected: _currency == 'IQD',
                onSelected: (_) => _chooseCurrency('IQD')),
              ChoiceChip(label: const Text('الدولار الأمريكي (USD)'),
                selected: _currency == 'USD',
                onSelected: _usdAvailable ? (_) => _chooseCurrency('USD') : null),
            ]),
            if (!_usdAvailable) const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('الدولار متاح بعد اعتماد سعر صرف حديث من إعدادات التبرع السريع في الموقع.',
                style: TextStyle(color: Colors.brown))),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _category,
              decoration: const InputDecoration(labelText: 'وجهة التبرع',
                border: OutlineInputBorder()),
              isExpanded: true,
              items: _categories.entries.map((entry) =>
                DropdownMenuItem<String>(value: entry.key,
                  child: Text(entry.value))).toList(),
              onChanged: (value) => setState(() => _category = value),
            ),
            const SizedBox(height: 14),
            Text('المبلغ ($symbol)', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 7, runSpacing: 7, children: [
              for (final option in values)
                ChoiceChip(
                  label: Text('$option $symbol'),
                  selected: amount == option,
                  onSelected: (_) => setState(() { _amount.text = option.toString(); _error = null; }),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'أو أدخل مبلغًا مخصصًا ($symbol)',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_currency == 'USD' && _usdAvailable) Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('المقابل التقريبي: $equivalent دينار عراقي — '
                      'سعر الصرف المعتمد: $_usdRate د.ع/دولار '
                      '(${_rateSource == 'cbi_auto' ? 'البنك المركزي العراقي' : 'سعر احتياطي معتمد'}). '
                      'يتحقق الخادم من السعر قبل الدفع.'),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.access_time_outlined, size: 18, color: _green),
                      const SizedBox(width: 6),
                      Expanded(child: Text(
                        _rateUpdatedInBaghdad == null
                            ? 'وقت آخر تحديث لسعر الصرف غير متاح'
                            : 'آخر تحديث لسعر الصرف: $_rateUpdatedInBaghdad',
                        style: const TextStyle(color: _green, fontSize: 13),
                      )),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _payment,
              decoration: const InputDecoration(labelText: 'طريقة الدفع',
                border: OutlineInputBorder()),
              isExpanded: true,
              items: _methods.entries.map((entry) =>
                DropdownMenuItem<String>(value: entry.key, child: Text(entry.value))).toList(),
              onChanged: _methods.isNotEmpty ? (value) => setState(() => _payment = value) : null,
            ),
            const SizedBox(height: 12),
            TextField(controller: _notes, maxLines: 2, maxLength: 500,
              decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)',
                border: OutlineInputBorder())),
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('يمكن معاينة خيارات التبرع. إتمام الدفع غير مفعل حتى تربط الجمعية بوابة دفع حقيقية ويكون متجر WooCommerce بالدينار العراقي.',
                style: TextStyle(color: Colors.brown))),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _green,
                minimumSize: const Size.fromHeight(48)),
              onPressed: _category != null &&
                _payment != null && !_sending ? _prepare : null,
              icon: _sending
                ? const SizedBox(width: 17, height: 17,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.volunteer_activism_outlined),
              label: Text(_sending ? 'جارٍ تجهيز التبرع...' : 'ادفع الآن'),
            ),
            const SizedBox(height: 8),
            const Text('هذه معاينة للتبرع فقط؛ الدفع الحقيقي غير متاح حاليًا.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54, fontSize: 12)),
          ],
        ]),
      ),
    );
  }
}
).hasMatch(name.trim()) || name.trim() == 'كفالة الأيتام' ? 'دعم الأيتام' : name;
        }
      }
      final methods = <String, String>{};
      for (final item in (raw['payment_methods'] as List? ?? const [])) {
        if (item is Map) {
          final id = (item['id'] ?? '').toString();
          final name = (item['name'] ?? '').toString();
          if (id.isNotEmpty && name.isNotEmpty) methods[id] = name;
        }
      }
      methods.putIfAbsent('preview_zaincash', () => 'ZainCash — زين كاش');
      methods.putIfAbsent('preview_qicard', () => 'QiCard — كي كارد');
      final usdRate = raw['usd_to_iqd_rate'] is num
          ? (raw['usd_to_iqd_rate'] as num).toDouble() : 0.0;
      final usdAvailable = raw['usd_available'] == true && usdRate > 0;
      final iqd = (raw['amounts'] as List? ?? const [])
          .map((value) => _int(value)).where((value) => value > 0).toList();
      final usd = (raw['usd_amounts'] as List? ?? const [])
          .map((value) => _int(value)).where((value) => value > 0).toList();

      if (!mounted) return;
      setState(() {
        _enabled = raw['enabled'] == true;
        _checkoutReady = raw['checkout_ready'] == true;
        _categories..clear()..addAll(categories);
        _methods..clear()..addAll(methods);
        _category = categories.containsKey(_category) ? _category
            : (categories.isNotEmpty ? categories.keys.first : null);
        _payment = methods.containsKey(_payment) ? _payment
            : (methods.isNotEmpty ? methods.keys.first : null);
        _minAmount = _int(raw['min_amount'], 1000);
        _maxAmount = _int(raw['max_amount'], 10000000);
        _usdMaximum = _int(raw['usd_max_amount']);
        _usdAvailable = usdAvailable;
        _usdRate = usdRate;
        _rateSource = (raw['usd_rate_source'] ?? '').toString();
        _usdRateUpdatedAt = _int(raw['usd_rate_updated_at']);
        if (!usdAvailable && _currency == 'USD') _currency = 'IQD';
        if (iqd.isNotEmpty) _iqdAmounts = iqd;
        if (usd.isNotEmpty) _usdAmounts = usd;
        _amount.text = (_currency == 'IQD' ? _iqdAmounts : _usdAmounts).first.toString();
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _chooseCurrency(String currency) {
    if (currency == 'USD' && !_usdAvailable) return;
    setState(() {
      _currency = currency;
      _amount.text = (currency == 'USD' ? _usdAmounts : _iqdAmounts).first.toString();
      _error = null;
    });
  }

  Future<void> _prepare() async {
    if (_sending || !_enabled) return;
    final amount = int.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0 || _category == null || _payment == null) {
      setState(() => _error = 'اختر التصنيف وطريقة الدفع وأدخل مبلغًا صحيحًا.');
      return;
    }
    final expectedIqd = _currency == 'USD' ? (amount * _usdRate).round() : amount;
    if ((_currency == 'USD' && (!_usdAvailable || amount > _usdMaximum)) ||
        expectedIqd < _minAmount || expectedIqd > _maxAmount) {
      setState(() => _error = 'المبلغ خارج الحدود المعتمدة للتبرع.');
      return;
    }

    setState(() => _error = null);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مراجعة التبرع'),
        content: Text('وجهة التبرع: ${_categories[_category]}\n'
            'المبلغ: $amount $_currency\n'
            'طريقة الدفع: ${_methods[_payment]}\n\n'
            'خدمة الدفع الإلكتروني قيد التفعيل. لم يتم خصم أي مبلغ أو إنشاء طلب.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(),
            child: const Text('حسنًا')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final values = _currency == 'IQD' ? _iqdAmounts : _usdAmounts;
    final amount = int.tryParse(_amount.text.trim()) ?? 0;
    final equivalent = (amount * _usdRate).round();
    final symbol = _currency == 'IQD' ? 'د.ع' : 'USD';
    return Card(
      margin: EdgeInsets.zero,
      color: const Color(0xFFF8F7F1),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('التبرع السريع', style: TextStyle(
            color: _green, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('اختر العملة والمبلغ والتصنيف، ثم أكمل الدفع داخل تطبيق الجمعية.'),
          if (_loading) const Padding(
            padding: EdgeInsets.all(22), child: Center(child: CircularProgressIndicator())),
          if (_error != null) Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(_error!, style: const TextStyle(color: Colors.red))),
          if (!_loading && _error != null)
            OutlinedButton.icon(onPressed: _refresh,
              icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
          if (!_loading && !_enabled)
            const Padding(padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('خدمة التبرع السريع غير مفعّلة حاليًا. يمكن للمسؤول تفعيلها من إعدادات التبرع السريع في WordPress.')),
          if (!_loading && _enabled) ...[
            const SizedBox(height: 16),
            const Text('عملة التبرع', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 9, children: [
              ChoiceChip(label: const Text('الدينار العراقي (IQD)'),
                selected: _currency == 'IQD',
                onSelected: (_) => _chooseCurrency('IQD')),
              ChoiceChip(label: const Text('الدولار الأمريكي (USD)'),
                selected: _currency == 'USD',
                onSelected: _usdAvailable ? (_) => _chooseCurrency('USD') : null),
            ]),
            if (!_usdAvailable) const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('الدولار متاح بعد اعتماد سعر صرف حديث من إعدادات التبرع السريع في الموقع.',
                style: TextStyle(color: Colors.brown))),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _category,
              decoration: const InputDecoration(labelText: 'وجهة التبرع',
                border: OutlineInputBorder()),
              isExpanded: true,
              items: _categories.entries.map((entry) =>
                DropdownMenuItem<String>(value: entry.key,
                  child: Text(entry.value))).toList(),
              onChanged: (value) => setState(() => _category = value),
            ),
            const SizedBox(height: 14),
            Text('المبلغ ($symbol)', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 7, runSpacing: 7, children: [
              for (final option in values)
                ChoiceChip(
                  label: Text('$option $symbol'),
                  selected: amount == option,
                  onSelected: (_) => setState(() { _amount.text = option.toString(); _error = null; }),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'أو أدخل مبلغًا مخصصًا ($symbol)',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (_currency == 'USD' && _usdAvailable) Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('المقابل التقريبي: $equivalent دينار عراقي — '
                      'سعر الصرف المعتمد: $_usdRate د.ع/دولار '
                      '(${_rateSource == 'cbi_auto' ? 'البنك المركزي العراقي' : 'سعر احتياطي معتمد'}). '
                      'يتحقق الخادم من السعر قبل الدفع.'),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.access_time_outlined, size: 18, color: _green),
                      const SizedBox(width: 6),
                      Expanded(child: Text(
                        _rateUpdatedInBaghdad == null
                            ? 'وقت آخر تحديث لسعر الصرف غير متاح'
                            : 'آخر تحديث لسعر الصرف: $_rateUpdatedInBaghdad',
                        style: const TextStyle(color: _green, fontSize: 13),
                      )),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _payment,
              decoration: const InputDecoration(labelText: 'طريقة الدفع',
                border: OutlineInputBorder()),
              isExpanded: true,
              items: _methods.entries.map((entry) =>
                DropdownMenuItem<String>(value: entry.key, child: Text(entry.value))).toList(),
              onChanged: _methods.isNotEmpty ? (value) => setState(() => _payment = value) : null,
            ),
            const SizedBox(height: 12),
            TextField(controller: _notes, maxLines: 2, maxLength: 500,
              decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)',
                border: OutlineInputBorder())),
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('يمكن معاينة خيارات التبرع. إتمام الدفع غير مفعل حتى تربط الجمعية بوابة دفع حقيقية ويكون متجر WooCommerce بالدينار العراقي.',
                style: TextStyle(color: Colors.brown))),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _green,
                minimumSize: const Size.fromHeight(48)),
              onPressed: _category != null &&
                _payment != null && !_sending ? _prepare : null,
              icon: _sending
                ? const SizedBox(width: 17, height: 17,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.volunteer_activism_outlined),
              label: Text(_sending ? 'جارٍ تجهيز التبرع...' : 'ادفع الآن'),
            ),
            const SizedBox(height: 8),
            const Text('هذه معاينة للتبرع فقط؛ الدفع الحقيقي غير متاح حاليًا.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54, fontSize: 12)),
          ],
        ]),
      ),
    );
  }
}
