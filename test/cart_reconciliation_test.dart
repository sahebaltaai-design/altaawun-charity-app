import 'package:flutter_test/flutter_test.dart';
import 'package:altaawun_charity_app/cart_reconciliation.dart';

void main() {
  test('missing product', () => expect(classifySponsorship(1, 12, []), CartMatch.missing));
  test('matching duration', () => expect(classifySponsorship(1, 12, [{'id': 1, 'quantity': 12}]), CartMatch.matching));
  test('different duration', () => expect(classifySponsorship(1, 12, [{'id': 1, 'quantity': 6}]), CartMatch.conflict));
  test('duplicate rows', () => expect(classifySponsorship(1, 12, [{'id': 1, 'quantity': 12}, {'id': 1, 'quantity': 12}]), CartMatch.conflict));
  test('variation requires review', () => expect(classifySponsorship(1, 12, [{'id': 1, 'quantity': 12, 'variation': [{'attribute': 'type'}]}]), CartMatch.conflict));
}
