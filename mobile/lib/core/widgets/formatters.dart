const _units = ['B', 'KB', 'MB', 'GB', 'TB'];

/// 41943040 becomes "40.0 MB".
String formatBytes(int? bytes) {
  if (bytes == null) return 'Unknown size';

  var value = bytes.toDouble();
  var unit = 0;

  while (value >= 1024 && unit < _units.length - 1) {
    value /= 1024;
    unit++;
  }

  final text = unit == 0
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(value >= 100 ? 0 : 1);

  return '$text ${_units[unit]}';
}

/// 320.0 becomes "320 m²", 185.5 becomes "185.5 m²".
String formatArea(double sqm) {
  final text = sqm == sqm.roundToDouble()
      ? sqm.toStringAsFixed(0)
      : sqm.toStringAsFixed(1);

  return '$text m²';
}
