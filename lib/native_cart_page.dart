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
          return ListView(padding: const EdgeInsets.all(16), children: [
            if (data['offline_snapshot'] == true)
              const Text('آخر نسخة محفوظة — الأسعار غير مؤكدة'),
            if (rows.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('سلة التكافل فارغة'))),
            for (final row in rows)
              if (row is Map)
                Card(child: ListTile(
                  leading: const Icon(Icons.volunteer_activism, color: Color(0xFF075C39)),
                  title: Text((row['name'] ?? '').toString()),
                  subtitle: Text('الكمية: ${row['quantity']} — ${row['unit_price'] ?? ''} ${row['currency'] ?? ''}'),
                )),
            const Text('معاينة السلة — التعديل والدفع غير متاحين في هذه الواجهة بعد.'),
          ]);
        },
      ),
    ),
  );
}
