import 'package:intl/intl.dart';

import '../health/pet_health.dart' show parseDay;

/// Lost-pet notices are ordinary `pets/` listings with a few extra fields, so
/// they use the rules, photos, messages and reports the app already has.
abstract final class LostPet {
  static const String typeField = 'listingType';
  static const String dateField = 'lostDate';
  static const String foundField = 'found';
  static const String lostType = 'lost';

  static bool isLost(Map<String, dynamic> data) => data[typeField] == lostType;

  /// True once the owner reported the pet as found.
  static bool isFound(Map<String, dynamic> data) =>
      isLost(data) && data[foundField] == true;

  /// `28 Aralık 2026 tarihinde kayboldu`, or just `Kayıp` without a date.
  static String describe(Map<String, dynamic> data) {
    final date = parseDay(data[dateField]);
    return date == null
        ? 'Kayıp'
        : '${DateFormat('d MMMM yyyy', 'tr_TR').format(date)} '
            'tarihinde kayboldu';
  }

  /// Text for sharing the notice outside the app. It never holds the owner's
  /// phone number: a shared text cannot be taken back.
  static String shareText(Map<String, dynamic> data) {
    String field(String key) => data[key]?.toString().trim() ?? '';
    return [
      'KAYIP: ${field('title')}',
      describe(data),
      if (field('location').isNotEmpty)
        'Son görüldüğü yer: ${field('location')}',
      if (field('type').isNotEmpty) 'Irkı: ${field('type')}',
      if (field('note').isNotEmpty) field('note'),
      'Gördüyseniz PetGuardian üzerinden sahibine yazın.',
    ].join('\n');
  }
}
