String formatRupiah(num value, {bool withPrefix = true}) {
  final intValue = value is int ? value : value.round();
  final digits = intValue.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final positionFromEnd = digits.length - i;
    buffer.write(digits[i]);
    if (positionFromEnd > 1 && positionFromEnd % 3 == 1) {
      buffer.write('.');
    }
  }
  final formatted = buffer.toString();
  final sign = intValue < 0 ? '-' : '';
  return withPrefix ? 'Rp $sign$formatted' : '$sign$formatted';
}
