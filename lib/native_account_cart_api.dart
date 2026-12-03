import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class NativeAccountCartApi {
  static const _storage = FlutterSecureStorage();

  static const _cacheKey = 'altaawun_account_cart_snapshot_v1';

  Future<Map<String, dynamic>> readCart() async {
    final token = await _storage.read(key: 'altaawun_token');
    if (token == null || token.isEmpty) {
      throw StateError('Login required');
    }
    late http.Response response;
    try {
      response = await http.get(
      Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun-native/v1/cart'),
      headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 15));
    } catch (_) {
      if (await _storage.read(key: 'altaawun_token') != token) {
        throw StateError('Account changed');
      }
      final raw = await _storage.read(key: _cacheKey);
      if (raw == null) rethrow;
      final cached = jsonDecode(raw);
      if (cached is! Map || cached['session'] != token || cached['cart'] is! Map) rethrow;
      if (await _storage.read(key: 'altaawun_token') != token) {
        throw StateError('Account changed');
      }
      return {...Map<String, dynamic>.from(cached['cart'] as Map), 'offline_snapshot': true};
    }
    if (await _storage.read(key: 'altaawun_token') != token) {
      throw StateError('Account changed');
    }
    if (response.statusCode != 200) {
      throw StateError('Account cart unavailable');
    }
    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic> ||
        data['account_id'] is! int ||
        (data['account_id'] as int) <= 0 ||
        data['items'] is! List) {
      throw const FormatException('Invalid account cart response');
    }
    await _storage.write(key: _cacheKey, value: jsonEncode({
      'session': token, 'cart': data,
    }));
    if (await _storage.read(key: 'altaawun_token') != token) {
      throw StateError('Account changed');
    }
    return {...data, 'offline_snapshot': false};
  }
}
