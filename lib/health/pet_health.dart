import 'package:cloud_firestore/cloud_firestore.dart';

import '../stuff/feed_filter.dart' show normalizeForSearch;

/// Kinds of health records an owner can keep.
enum HealthRecordType {
  vaccine('Aşı'),
  internalParasite('İç parazit'),
  externalParasite('Dış parazit'),
  checkup('Muayene'),
  medicine('İlaç'),
  surgery('Ameliyat'),
  other('Diğer');

  const HealthRecordType(this.label);

  final String label;

  static HealthRecordType fromName(Object? name) => values.firstWhere(
        (type) => type.name == name,
        orElse: () => HealthRecordType.other,
      );
}

/// Day precision is all a health book needs, and a plain `yyyy-MM-dd` text
/// cannot shift to another day when the phone changes its time zone.
String dayKey(DateTime date) => '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// Reads a `yyyy-MM-dd` text, or returns null when it is not a real day.
DateTime? parseDay(Object? raw) {
  if (raw is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) {
    return null;
  }
  final date = DateTime.tryParse(raw);
  return date != null && dayKey(date) == raw ? date : null;
}

/// Whole days from [from] to [to], unaffected by daylight saving changes.
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;

/// Reads a weight typed by a Turkish user (`4,2`), or null when unusable.
double? parseWeight(String input) {
  final value = double.tryParse(input.trim().replaceAll(',', '.'));
  if (value == null || !value.isFinite || value <= 0 || value > 1000) {
    return null;
  }
  return (value * 100).round() / 100;
}

/// `4.2` -> `4,2 kg`
String formatWeight(double kg) {
  final text = kg.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '${text.replaceAll('.', ',')} kg';
}

class HealthRecord {
  const HealthRecord({
    required this.id,
    required this.type,
    required this.title,
    required this.date,
    this.nextDate,
    this.note = '',
  });

  final String id;
  final HealthRecordType type;

  /// What was done, e.g. "Karma aşı". May be empty.
  final String title;
  final DateTime date;

  /// When it is due again, as entered by the owner.
  final DateTime? nextDate;
  final String note;

  String get label => title.isEmpty ? type.label : title;

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type.name,
        'title': title,
        'date': dayKey(date),
        if (nextDate != null) 'nextDate': dayKey(nextDate!),
        'note': note,
      };

  static HealthRecord? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final date = parseDay(raw['date']);
    if (date == null) return null;
    return HealthRecord(
      id: raw['id']?.toString() ?? '',
      type: HealthRecordType.fromName(raw['type']),
      title: raw['title']?.toString() ?? '',
      date: date,
      nextDate: parseDay(raw['nextDate']),
      note: raw['note']?.toString() ?? '',
    );
  }
}

class WeightEntry {
  const WeightEntry({required this.id, required this.date, required this.kg});

  final String id;
  final DateTime date;
  final double kg;

  Map<String, dynamic> toMap() => {'id': id, 'date': dayKey(date), 'kg': kg};

  static WeightEntry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final date = parseDay(raw['date']);
    final kg = raw['kg'];
    if (date == null || kg is! num || !kg.isFinite || kg <= 0) return null;
    return WeightEntry(
      id: raw['id']?.toString() ?? '',
      date: date,
      kg: kg.toDouble(),
    );
  }
}

/// Something the owner still has to do.
class DueItem {
  const DueItem({required this.record, required this.daysLeft});

  final HealthRecord record;

  /// Negative when the date has passed.
  final int daysLeft;

  bool get isOverdue => daysLeft < 0;

  String get whenText {
    if (daysLeft == 0) return 'Bugün';
    if (daysLeft == 1) return 'Yarın';
    return isOverdue ? '${-daysLeft} gün geçti' : '$daysLeft gün kaldı';
  }
}

/// One of the owner's own pets. Unlike `pets/`, nobody else can see this.
class HealthPet {
  const HealthPet({
    required this.id,
    required this.name,
    this.species = '',
    this.birthDate,
    this.records = const [],
    this.weights = const [],
  });

  final String id;
  final String name;
  final String species;
  final DateTime? birthDate;

  /// Newest first.
  final List<HealthRecord> records;

  /// Oldest first, the order a chart needs.
  final List<WeightEntry> weights;

  static HealthPet fromMap(String id, Map<String, dynamic> data) {
    List<T> read<T>(Object? raw, T? Function(Object?) parse) => [
          if (raw is List)
            for (final item in raw) ?parse(item),
        ];
    return HealthPet(
      id: id,
      name: data['name']?.toString() ?? '',
      species: data['species']?.toString() ?? '',
      birthDate: parseDay(data['birthDate']),
      records: read(data['records'], HealthRecord.fromMap)
        ..sort((a, b) => b.date.compareTo(a.date)),
      weights: read(data['weights'], WeightEntry.fromMap)
        ..sort((a, b) => a.date.compareTo(b.date)),
    );
  }

  /// `2 yaş 3 ay`, or null without a usable birth date.
  String? ageText(DateTime now) {
    final birth = birthDate;
    if (birth == null || birth.isAfter(now)) return null;
    var months = (now.year - birth.year) * 12 + now.month - birth.month;
    if (now.day < birth.day) months--;
    final years = months ~/ 12;
    final rest = months % 12;
    if (years == 0) return rest == 0 ? '1 aydan küçük' : '$rest ay';
    return rest == 0 ? '$years yaş' : '$years yaş $rest ay';
  }

  /// Open reminders, the most urgent first.
  ///
  /// A due date is settled once the same thing was recorded again later, so
  /// entering this year's vaccine also closes last year's reminder.
  List<DueItem> due(DateTime now) {
    bool same(HealthRecord a, HealthRecord b) =>
        a.type == b.type &&
        normalizeForSearch(a.title.trim()) ==
            normalizeForSearch(b.title.trim());
    return [
      for (final record in records)
        if (record.nextDate != null &&
            !records.any(
              (other) => same(other, record) && other.date.isAfter(record.date),
            ))
          DueItem(
            record: record,
            daysLeft: daysBetween(now, record.nextDate!),
          ),
    ]..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
  }
}

/// Reads and writes the health book of one user.
///
/// It lives under `users/{uid}/private`, which firestore.rules already limits
/// to its owner, so the feature needs no rule change.
class PetHealthStore {
  PetHealthStore(this._db, this._uid);

  final FirebaseFirestore _db;
  final String _uid;

  CollectionReference<Map<String, dynamic>> get _private =>
      _db.collection('users').doc(_uid).collection('private');

  /// Unique id for a new record or weight.
  String newId() => _private.doc().id;

  Stream<List<HealthPet>> watchPets() => _private
      .where('kind', isEqualTo: 'health')
      .snapshots()
      .map((snapshot) => [
            for (final doc in snapshot.docs)
              HealthPet.fromMap(doc.id, doc.data()),
          ]..sort((a, b) => a.name.toLowerCase().compareTo(
                b.name.toLowerCase(),
              )));

  Stream<HealthPet?> watchPet(String petId) =>
      _private.doc(petId).snapshots().map((doc) {
        final data = doc.data();
        return data == null ? null : HealthPet.fromMap(doc.id, data);
      });

  /// Creates a pet, or updates the profile of [petId].
  Future<void> savePet({
    String? petId,
    required String name,
    required String species,
    DateTime? birthDate,
  }) =>
      _private.doc(petId ?? 'health_${newId()}').set({
        'kind': 'health',
        'name': name,
        'species': species,
        'birthDate': birthDate == null ? null : dayKey(birthDate),
      }, SetOptions(merge: true));

  Future<void> deletePet(String petId) => _private.doc(petId).delete();

  // arrayUnion/arrayRemove instead of rewriting the list: two devices that add
  // a record at the same time both keep theirs.
  Future<void> addRecord(String petId, HealthRecord record) =>
      _private.doc(petId).update({
        'records': FieldValue.arrayUnion([record.toMap()]),
      });

  Future<void> removeRecord(String petId, HealthRecord record) =>
      _removeById(petId, 'records', record.id);

  Future<void> addWeight(String petId, WeightEntry entry) =>
      _private.doc(petId).update({
        'weights': FieldValue.arrayUnion([entry.toMap()]),
      });

  Future<void> removeWeight(String petId, WeightEntry entry) =>
      _removeById(petId, 'weights', entry.id);

  Future<void> _removeById(String petId, String field, String id) async {
    final doc = _private.doc(petId);
    final list = (await doc.get()).data()?[field];
    final matches = [
      if (list is List)
        for (final item in list)
          if (item is Map && item['id'] == id) item,
    ];
    if (matches.isEmpty) return;
    await doc.update({field: FieldValue.arrayRemove(matches)});
  }
}
