import 'dart:convert';
import 'package:http/http.dart' as http;

/// Isolated Store API session. Never creates a new cart implicitly.
/// The caller must supply a token obtained from the existing checkout session.
class NativeCheckoutSession {
  NativeCheckoutSession({required String cartToken, required this.client})
      : _cartToken = cartToken {
    if (cartToken.trim().isEmpty) {
      throw ArgumentError('Existing cart token required');
    }
  }

  final http.Client client;
  String _cartToken;
  static const _base = 'https://www.aytamaliraq.com/wp-json/wc/store/v1';

  Future<Map<String, dynamic>> readCart() => _read('cart');
  Future<Map<String, dynamic>> readCheckout() => _read('checkout');

  Future<Map<String, dynamic>> _read(String path) async {
    final response = await client.get(
      Uri.parse('$_base/$path'),
      headers: {'Cart-Token': _cartToken, 'Accept': 'application/json'},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw StateError('Checkout session unavailable');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid checkout response');
    }
    if (path == 'cart' && (decoded['items'] is! List || decoded['totals'] is! Map)) {
      throw const FormatException('Invalid cart response');
    }
    final renewed = response.headers['cart-token'];
    if (renewed != null && renewed.isNotEmpty) _cartToken = renewed;
    return decoded;
  }
}
