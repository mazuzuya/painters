// Tuning values, read from assets/json/tweaks.json (each entry's "value").
import 'dart:convert';

import 'package:flutter/services.dart';

class Tweaks {
  final Map<String, Object?> _values;
  final Map<String, List<void Function(Object?)>> _subs = {};

  Tweaks(this._values);

  static Future<Tweaks> load() async {
    final raw = jsonDecode(await rootBundle.loadString('assets/json/tweaks.json')) as Map<String, dynamic>;
    return Tweaks({for (final e in raw.entries) e.key: (e.value as Map)['value']});
  }

  Object? get(String k) => _values[k];
  double n(String k) => (_values[k] as num?)?.toDouble() ?? 0;
  int i(String k) => n(k).round();
  bool b(String k) => _values[k] == true;

  void set(String k, Object? v) {
    _values[k] = v;
    for (final f in _subs[k] ?? const []) {
      f(v);
    }
  }

  void Function() subscribe(String k, void Function(Object?) f) {
    (_subs[k] ??= []).add(f);
    return () => _subs[k]?.remove(f);
  }
}
