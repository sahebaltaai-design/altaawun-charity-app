import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Guest cart transport only. Account linking and mutations are not enabled.
class NativeCartApi {
  static const _storage = FlutterSecureStorage();
  static const _key = 'altaawun_native_guest_cart_token_v1';
  static final _uri = Uri.https('www.aytamaliraq.com', '/wp-json/wc/store/v1/cart');
  Future<Map<String, dynamic>>? _pending;

  Future<Map<String, dynamic>> fetchCart() {
    return _pending ??= _fetch().whenComplete(() { _pending = null; });
  }

  Future<Map<String, dynamic>> _fetch() async {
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
}
