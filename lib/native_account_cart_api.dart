import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class NativeAccountCartApi {
  static const _storage = FlutterSecureStorage();

  Future<Map<String, dynamic>> readCart() async {
    final token = await _storage.read(key: 'altaawun_token');
    if (token == null || token.isEmpty) {
      throw StateError('Login required');
    }
    final response = await http.get(
      Uri.parse('https://www.aytamaliraq.com/wp-json/altaawun-native/v1/cart'),
      headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
    ).timeout(const Duration(seconds: 15));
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
    return data;
  }
}
