enum CartMatch { matching, missing, conflict }

CartMatch classifySponsorship(int productId, int months, List<dynamic> rows) {
  final found = rows.where((row) => row is Map && row['id'] == productId).toList();
  if (found.isEmpty) return CartMatch.missing;
  if (found.length != 1) return CartMatch.conflict;
  final row = found.single as Map;
  if (row['quantity'] != months) return CartMatch.conflict;
  if (row['variation'] is List && (row['variation'] as List).isNotEmpty) return CartMatch.conflict;
  return CartMatch.matching;
}
