import 'seat_models.dart';

/// -- One seat group: every seat with the same prefix ("A", "Boys"), matched without case. A card on the Seats screen.
class SeatGroup {
  SeatGroup(this.name, List<SeatModel> seats) : seats = [...seats]..sort((a, b) => a.number.compareTo(b.number));

  /// The prefix as stored ("Boys").
  final String name;

  /// Its seats, by number.
  final List<SeatModel> seats;

  List<int> get numbers => [for (final s in seats) s.number];

  /// "1–50", "1–20, 25".
  String get rangesLabel => XSeatGroups.ranges(numbers);

  /// The number after the highest seat.
  int get nextNumber => seats.isEmpty ? 1 : seats.last.number + 1;

  /// Numbers between 1 and the highest seat that have no seat (e.g. one was deleted).
  List<int> get missing {
    final have = numbers.toSet();
    return [
      for (var n = 1; n < nextNumber; n++)
        if (!have.contains(n)) n,
    ];
  }

  bool has(int number) => seats.any((s) => s.number == number);
}

/// -- Seat group rules, the same as the database (`seat_group_name`, `add_seats`, the generated `label`).
class XSeatGroups {
  XSeatGroups._();

  static final _prefix = RegExp(r'^[A-Za-z0-9]{1,5}$');

  /// Null when [value] is a valid prefix, otherwise the message.
  static String? prefixError(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Enter a prefix, like A or Boys.';
    if (!_prefix.hasMatch(v)) return 'Use 1 to 5 letters or numbers, like A or Boys.';
    return null;
  }

  /// The groups of [seats] (not deleted), sorted by name without case.
  static List<SeatGroup> groupsOf(List<SeatModel> seats) {
    final byKey = <String, List<SeatModel>>{};
    for (final seat in seats) {
      if (seat.deletedAt == null) byKey.putIfAbsent(seat.series.toLowerCase(), () => []).add(seat);
    }
    final keys = byKey.keys.toList()..sort(_compareNames);
    return [for (final key in keys) SeatGroup(byKey[key]!.first.series, byKey[key]!)];
  }

  /// The existing group called [name] (any case), or null.
  static SeatGroup? find(List<SeatModel> seats, String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return null;
    return groupsOf(seats).where((g) => g.name.toLowerCase() == key).firstOrNull;
  }

  /// How [typed] will be stored: an existing group's spelling, or a new one-letter prefix in upper case.
  static String storedName(List<SeatModel> seats, String typed) {
    final v = typed.trim();
    return find(seats, v)?.name ?? (v.length == 1 ? v.toUpperCase() : v);
  }

  /// The seat label, as the database makes it: "A12" for one letter, otherwise "Boys-12".
  static String label(String series, int number) =>
      RegExp(r'^[A-Za-z]$').hasMatch(series) ? '$series$number' : '$series-$number';

  /// "45–50, 7" from [numbers].
  static String ranges(Iterable<int> numbers) {
    final sorted = numbers.toSet().toList()..sort();
    final parts = <String>[];
    var i = 0;
    while (i < sorted.length) {
      var j = i;
      while (j + 1 < sorted.length && sorted[j + 1] == sorted[j] + 1) {
        j++;
      }
      parts.add(i == j ? '${sorted[i]}' : '${sorted[i]}–${sorted[j]}');
      i = j + 1;
    }
    return parts.join(', ');
  }

  /// Numbers of [from]..[to] that already exist in [group].
  static List<int> taken(SeatGroup? group, int from, int to) => [
    if (group != null)
      for (final n in group.numbers)
        if (n >= from && n <= to) n,
  ];

  /// "Boys 12 already exists." / "Boys 45–50 already exist." (same words as the server).
  static String existsMessage(String name, List<int> numbers) =>
      '$name ${ranges(numbers)} already exist${numbers.length == 1 ? 's' : ''}.';

  /// Letters first in A–Z order (any case), and "A2" before "A10".
  static int _compareNames(String a, String b) {
    final pattern = RegExp(r'^(\D*)(\d*)$');
    final ma = pattern.firstMatch(a), mb = pattern.firstMatch(b);
    if (ma != null && mb != null && ma.group(1) == mb.group(1) && ma.group(2)!.isNotEmpty && mb.group(2)!.isNotEmpty) {
      return int.parse(ma.group(2)!).compareTo(int.parse(mb.group(2)!));
    }
    return a.compareTo(b);
  }
}
