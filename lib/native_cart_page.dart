import 'package:flutter/material.dart';
import 'native_account_cart_api.dart';

class NativeCartPage extends StatefulWidget {
  const NativeCartPage({super.key});
  @override
  State<NativeCartPage> createState() => _NativeCartPageState();
}

class _NativeCartPageState extends State<NativeCartPage> {
  final api = NativeAccountCartApi();
  late Future<Map<String, dynamic>> cart;
  @override
  void initState() {
    super.initState();
    cart = api.readCart();
  }
  void refresh() => setState(() { cart = api.readCart(); });
  String _amount(dynamic value) {
    final n = double.tryParse(value.toString());
    return n == null ? '—' : n.toStringAsFixed(2);
  }
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('بيت التكافل'), actions: [
        IconButton(onPressed: refresh, icon: const Icon(Icons.refresh), tooltip: 'تحديث السلة'),
      ]),
      body: FutureBuilder<Map<String, dynamic>>(
        future: cart,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('تعذر قراءة سلة الحساب'),
              TextButton(onPressed: refresh, child: const Text('إعادة المحاولة')),
            ]));
          }
          final data = snapshot.data!;
          final rows = data['items'] as List;
          final currencies = rows.whereType<Map>().map((r) => r['currency']).toSet();
          final totals = rows.whereType<Map>().map((r) => double.tryParse(r['line_total'].toString())).toList();
          final canTotal = rows.isNotEmpty && currencies.length == 1 && totals.length == rows.length && totals.every((n) => n != null);
          return ListView(padding: const EdgeInsets.all(16), children: [
            if (data['offline_snapshot'] == true)
              const Text('آخر نسخة محفوظة — الأسعار غير مؤكدة'),
            if (rows.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('سلة التكافل فارغة'))),
            for (final row in rows)
              if (row is Map)
                Card(child: ListTile(
                  leading: (row['image'] ?? '').toString().startsWith('https://')
                      ? Image.network(row['image'].toString(), width: 56, height: 56, fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(Icons.volunteer_activism, color: Color(0xFF075C39)))
                      : const Icon(Icons.volunteer_activism, color: Color(0xFF075C39)),
                  title: Text((row['name'] ?? '').toString()),
                  subtitle: Text(
                    "${row['is_sponsorship'] == true ? 'مدة الكفالة: ${row['sponsorship_months']} شهر' : 'الكمية: ${row['quantity']}'}\n"
                    "المبلغ: ${_amount(row['line_total'])} ${row['currency'] ?? ''}"),
                )),
            if (canTotal)
              ListTile(title: const Text('المجموع التقديري قبل الرسوم والخصومات'),
                trailing: Text('${_amount(totals.fold<double>(0, (sum, n) => sum + (n ?? 0)))} ${currencies.first ?? ""}')),
            const Text('معاينة السلة — التعديل والدفع غير متاحين في هذه الواجهة بعد.'),
          ]);
        },
      ),
    ),
  );
}
