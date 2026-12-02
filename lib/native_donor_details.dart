import 'package:flutter/material.dart';

/// Collects a draft only; does not submit an order or charge a donor.
class NativeDonorDetails extends StatefulWidget {
  const NativeDonorDetails({super.key});
  @override
  State<NativeDonorDetails> createState() => _NativeDonorDetailsState();
}
class _NativeDonorDetailsState extends State<NativeDonorDetails> {
  final form = GlobalKey<FormState>();
  final fields = <String, TextEditingController>{
    for (final key in ['first_name','last_name','email','phone','country','state','city','address_1'])
      key: TextEditingController(),
  };
  @override
  void initState() {
    super.initState();
    fields['country']!.text = WidgetsBinding.instance.platformDispatcher.locale.countryCode ?? '';
  }
  @override
  void dispose() {
    for (final c in fields.values) { c.dispose(); }
    super.dispose();
  }
  Widget field(String key, String label, {bool required = false, TextInputType? keyboard}) =>
    Padding(padding: const EdgeInsets.only(bottom: 12), child: TextFormField(
      controller: fields[key], keyboardType: keyboard,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      validator: (value) {
        final v = value?.trim() ?? '';
        if (required && v.isEmpty) return 'هذا الحقل مطلوب';
        if (key == 'email' && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v)) return 'البريد غير صالح';
        if (key == 'country' && !RegExp(r'^[A-Za-z]{2}$').hasMatch(v)) return 'أدخل رمز الدولة من حرفين';
        return null;
      },
    ));
  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl,
    child: Scaffold(appBar: AppBar(title: const Text('معلومات المتبرع')),
      body: Form(key: form, child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('المتابعة كضيف — نموذج تجريبي، لا يتم إنشاء طلب أو دفع'),
        const SizedBox(height: 16),
        field('first_name','الاسم الأول', required: true),
        field('last_name','اسم العائلة', required: true),
        field('email','البريد الإلكتروني', required: true, keyboard: TextInputType.emailAddress),
        field('country','رمز الدولة مثل IQ أو US', required: true),
        field('phone','الهاتف مع مفتاح الدولة', required: true, keyboard: TextInputType.phone),
        field('state','المحافظة أو الولاية (اختياري)'),
        field('city','المدينة (اختياري)'),
        field('address_1','العنوان (اختياري)'),
        FilledButton(onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, {for (final e in fields.entries) e.key: e.value.text.trim()});
          }
        }, child: const Text('تأكيد المعلومات التجريبية')),
      ]))));
}
