import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Guest cart transport. Account linking is not enabled.
class NativeCartApi {
  static const _storage = FlutterSecureStorage();
  static const _key = 'altaawun_native_guest_cart_token_v1';
  static final _uri = Uri.https('www.aytamaliraq.com', '/wp-json/wc/store/v1/cart');
  Future<Map<String, dynamic>>? _pending;
  bool _mutating = false;

  Future<void> _requireGuest() async {
    final account = await _storage.read(key: 'altaawun_token');
    if (account != null && account.isNotEmpty) {
      throw StateError('Guest preview unavailable while signed in');
    }
  }

  Future<Map<String, dynamic>> fetchCart() {
    if (_mutating) throw StateError('Cart update in progress');
    return _pending ??= _fetch().whenComplete(() { _pending = null; });
  }

  Future<Map<String, dynamic>> _fetch() async {
    await _requireGuest();
    final token = await _storage.read(key: _key);
    final response = await http.get(_uri, headers: {
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Cart-Token': token,
    }).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw StateError('Cart request failed: ${response.statusCode}');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map<String, dynamic> || data['items'] is! List) {
      throw const FormatException('Invalid cart response');
    }
    final nextToken = response.headers['cart-token'];
    if (nextToken != null && nextToken.isNotEmpty) {
      await _storage.write(key: _key, value: nextToken);
    }
    return data;
  }
  Future<Map<String, dynamic>> addItem(int productId, int quantity) =>
      _mutate('add-item', {'id': productId, 'quantity': quantity});

  Future<Map<String, dynamic>> updateItem(String key, int quantity) =>
      _mutate('update-item', {'key': key, 'quantity': quantity});

  Future<Map<String, dynamic>> removeItem(String key) =>
      _mutate('remove-item', {'key': key});

  // Explicit user actions only; never retry a mutation automatically.
  Future<Map<String, dynamic>> _mutate(String action, Map<String, dynamic> body) async {
    if (_mutating || _pending != null) throw StateError('Cart request in progress');
    final quantity = body['quantity'];
    if (quantity != null && (quantity is! int || quantity < 1 || quantity > 120)) {
      throw ArgumentError('Invalid quantity');
    }
    if (body.containsKey('id') && (body['id'] as int) <= 0) throw ArgumentError('Invalid product');
    if (body.containsKey('key') && (body['key'] as String).isEmpty) throw ArgumentError('Invalid item key');
    _mutating = true;
    try {
      await _requireGuest();
    final token = await _storage.read(key: _key);
      if (token == null || token.isEmpty) throw StateError('Fetch cart first');
      final response = await http.post(
        _uri.replace(path: '${_uri.path}/$action'),
        headers: {'Accept': 'application/json', 'Content-Type': 'application/json', 'Cart-Token': token},
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw StateError('Cart update failed: ${response.statusCode}');
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map<String, dynamic> || data['items'] is! List) throw const FormatException('Invalid cart');
      final nextToken = response.headers['cart-token'];
      if (nextToken != null && nextToken.isNotEmpty) await _storage.write(key: _key, value: nextToken);
      return data;
    } finally {
      _mutating = false;
    }
  }
}
