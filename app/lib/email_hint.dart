// E-postadaki alan adı yazım hatası: "001@ogr.dpu.edu.te" → "001@ogr.dpu.edu.tr". Firebase her adresle hesap açar;
// yanlış adresle açılan hesaba sonra doğru adresle girilemiyordu. Öneri yalnızca gösterilir, engellemez.

const _known = {
  'edu.tr':
      1, // üniversiteler; .edu.az gibi gerçek adresleri yakalamasın diye yalnızca tek harf farkı
  'gmail.com': 2,
  'hotmail.com': 2,
  'outlook.com': 2,
  'icloud.com': 2,
  'yahoo.com': 2,
  'yandex.com': 2,
};

/// Alan adının sonu bilinen bir sona çok yakın ama aynı değilse düzeltilmiş adres, yoksa null.
String? emailSuggestion(String email) {
  final e = email.trim().toLowerCase();
  final at = e.lastIndexOf('@');
  if (at < 1 || at == e.length - 1) return null;
  final labels = e.substring(at + 1).split('.');
  String? best;
  var bestD = 99;
  for (final MapEntry(key: tail, value: max) in _known.entries) {
    final n = tail.split('.').length;
    if (labels.length < n) continue;
    final d = _distance(labels.sublist(labels.length - n).join('.'), tail);
    if (d == 0) return null; // bilinen bir son: doğru
    if (d <= max && d < bestD) {
      bestD = d;
      best =
          '${e.substring(0, at + 1)}${[...labels.sublist(0, labels.length - n), tail].join('.')}';
    }
  }
  return best;
}

int _distance(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = [i, ...List.filled(b.length, 0)];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = [
        prev[j] + 1,
        cur[j - 1] + 1,
        prev[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
    }
    prev = cur;
  }
  return prev[b.length];
}
