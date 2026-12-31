/// Converts a typed euro amount to cents, for example "5,70" to 570.
///
/// Accepts a comma or dot decimal separator with at most two digits after it.
/// Returns null when the input is blank, malformed, not positive or too large.
int? parseExpenseAmount(String input) {
  final value = input.trim();
  if (value.isEmpty) return null;
  final match = RegExp(r'^([0-9]+)(?:[,.]([0-9]{1,2}))?$').firstMatch(value);
  if (match == null || match.end != value.length) return null;
  final cents =
      BigInt.parse(match.group(1)!) * BigInt.from(100) +
      BigInt.parse((match.group(2) ?? '').padRight(2, '0'));
  if (cents > BigInt.from(9223372036854775807)) return null;
  if (cents == BigInt.zero) return null;
  return cents.toInt();
}
