import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:petguardian/health/health_book_page.dart';
import 'package:petguardian/health/pet_health.dart';
import 'package:petguardian/health/weight_chart.dart';
import 'package:petguardian/stuff/lost_pet.dart';

HealthRecord record(
  String id,
  String date, {
  String? next,
  String title = 'Karma aşı',
  HealthRecordType type = HealthRecordType.vaccine,
}) =>
    HealthRecord(
      id: id,
      type: type,
      title: title,
      date: parseDay(date)!,
      nextDate: parseDay(next),
    );

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  group('parsing', () {
    test('days round-trip and junk is rejected', () {
      expect(dayKey(DateTime(2026, 3, 5, 23, 59)), '2026-03-05');
      expect(parseDay('2026-03-05'), DateTime(2026, 3, 5));
      for (final junk in ['2026-02-30', '5.3.2026', '', null, 7]) {
        expect(parseDay(junk), isNull, reason: '$junk');
      }
    });

    test('weights accept a comma and refuse nonsense', () {
      expect(parseWeight('4,2'), 4.2);
      expect(parseWeight(' 12.345 '), 12.35);
      for (final junk in ['', 'abc', '0', '-3', '1001', 'NaN', 'Infinity']) {
        expect(parseWeight(junk), isNull, reason: junk);
      }
      expect(formatWeight(4.2), '4,2 kg');
      expect(formatWeight(10), '10 kg');
      expect(formatWeight(0.05), '0,05 kg');
    });

    test('a damaged document still opens with its good parts', () {
      final pet = HealthPet.fromMap('p', {
        'name': 'Pati',
        'birthDate': 'dün',
        'records': [
          'x',
          {'date': 'bozuk'},
          {'id': 'a', 'type': 'yeni-tür', 'date': '2026-01-01'},
        ],
        'weights': [
          {'date': '2026-01-01', 'kg': -1},
          {'date': '2026-01-02', 'kg': 4},
        ],
      });
      expect(pet.birthDate, isNull);
      expect(pet.records.single.type, HealthRecordType.other);
      expect(pet.records.single.label, 'Diğer');
      expect(pet.weights.single.kg, 4.0);
      expect(HealthPet.fromMap('p', {'records': 'x'}).records, isEmpty);
    });
  });

  group('HealthPet', () {
    test('age in years and months', () {
      String? age(DateTime birth) =>
          HealthPet(id: 'p', name: 'x', birthDate: birth)
              .ageText(DateTime(2026, 12, 28));
      expect(age(DateTime(2024, 9, 28)), '2 yaş 3 ay');
      expect(age(DateTime(2024, 12, 29)), '1 yaş 11 ay');
      expect(age(DateTime(2025, 12, 28)), '1 yaş');
      expect(age(DateTime(2026, 12, 1)), '1 aydan küçük');
      expect(age(DateTime(2027)), isNull);
    });

    test('a later record settles the earlier reminder', () {
      final now = DateTime(2026, 12, 28, 15);
      final pet = HealthPet(id: 'p', name: 'x', records: [
        record('new', '2026-12-01', next: '2027-12-01', title: 'KARMA AŞI '),
        record('old', '2025-12-01', next: '2026-12-01'),
        record('rabies', '2025-12-20', next: '2026-12-20', title: 'Kuduz'),
        record('tick', '2026-12-01',
            next: '2026-12-29',
            title: '',
            type: HealthRecordType.externalParasite),
        record('none', '2026-01-01', title: 'Muayene'),
      ]);
      final due = pet.due(now);
      expect(due.map((d) => d.record.id), ['rabies', 'tick', 'new']);
      expect(due.map((d) => d.whenText), [
        '8 gün geçti',
        'Yarın',
        '338 gün kaldı',
      ]);
      expect(due.first.isOverdue, isTrue);
      expect(pet.due(DateTime(2026, 12, 29)).elementAt(1).whenText, 'Bugün');
    });
  });

  group('PetHealthStore', () {
    test('adds, removes and keeps records when the profile changes', () async {
      final db = FakeFirebaseFirestore();
      final store = PetHealthStore(db, 'me');
      await db.doc('users/me/private/contact').set({'phoneNumber': '1'});
      await store.savePet(name: 'Pati', species: 'Kedi');
      final id = (await store.watchPets().first).single.id;

      final a = record('a', '2026-01-01', next: '2027-01-01');
      final b = record('b', '2026-02-01');
      await store.addRecord(id, a);
      await store.addRecord(id, b);
      final w = WeightEntry(id: 'w', date: DateTime(2026, 2), kg: 4.2);
      await store.addWeight(id, w);
      await store.savePet(petId: id, name: 'Pati Su', species: 'Kedi');

      var pet = (await store.watchPet(id).first)!;
      expect(pet.name, 'Pati Su');
      expect(pet.records.map((r) => r.id), ['b', 'a']);
      expect(pet.weights.single.kg, 4.2);

      await store.removeRecord(id, a);
      await store.removeWeight(id, w);
      pet = (await store.watchPet(id).first)!;
      expect(pet.records.single.id, 'b');
      expect(pet.weights, isEmpty);

      await store.deletePet(id);
      expect(await store.watchPets().first, isEmpty);
      expect((await db.doc('users/me/private/contact').get()).exists, isTrue);
    });
  });

  group('LostPet', () {
    test('tells notices from adoption listings', () {
      expect(LostPet.isLost({'title': 'x'}), isFalse);
      expect(LostPet.isFound({'found': true}), isFalse);
      expect(LostPet.isFound({'listingType': 'lost', 'found': true}), isTrue);
    });

    test('the shared text has no phone number', () {
      final text = LostPet.shareText({
        'title': 'Pati',
        'listingType': 'lost',
        'lostDate': '2026-12-28',
        'location': 'Kadıköy',
        'type': 'Tekir',
        'note': 'Mavi tasmalı',
        'phone': '05550000000',
        'fullName': 'Biri',
      });
      expect(text, contains('KAYIP: Pati'));
      expect(text, contains('28 Aralık 2026 tarihinde kayboldu'));
      expect(text, contains('Kadıköy'));
      expect(text, isNot(contains('0555')));
      expect(text, isNot(contains('Biri')));
      expect(LostPet.describe({'lostDate': 'x'}), 'Kayıp');
    });
  });

  group('screens', () {
    Widget app(Widget home) => MaterialApp(
          supportedLocales: const [Locale('tr')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: home,
        );

    testWidgets('from an empty book to a pet with records and weights',
        (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = PetHealthStore(FakeFirebaseFirestore(), 'me');
      await tester.pumpWidget(app(HealthBookPage(store: store)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hayvanınızı ekleyin'), findsOneWidget);

      await tester.tap(find.text('Hayvan ekle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('İsim yazın.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Pati');
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pati'));
      await tester.pumpAndSettle();

      Future<void> weigh(String kg) async {
        await tester.tap(find.text('Kilo ekle'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), kg);
        await tester.tap(find.text('Kaydet'));
        await tester.pumpAndSettle();
      }

      await weigh('dört');
      expect(find.textContaining('Kiloyu sayı olarak'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '4');
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.byType(WeightChart), findsNothing);
      await weigh('4,5');
      expect(find.byType(WeightChart), findsOneWidget);

      await tester.tap(find.text('Kayıt ekle'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Kuduz aşısı');
      await tester.ensureVisible(find.text('Sonraki tarih (isteğe bağlı)'));
      await tester.tap(find.text('Sonraki tarih (isteğe bağlı)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tamam'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Kaydet'));
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(find.text('Sıradaki işler'), findsOneWidget);
      expect(find.textContaining('Kuduz aşısı: Yarın'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('4,5 kg'), findsOneWidget);
      expect(find.textContaining('Kuduz aşısı: Yarın'), findsOneWidget);
    });

    testWidgets('deleting a pet asks first', (tester) async {
      final store = PetHealthStore(FakeFirebaseFirestore(), 'me');
      await store.savePet(petId: 'health_p', name: 'Pati', species: '');
      await tester.pumpWidget(app(HealthBookPage(store: store)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pati'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sil'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vazgeç'));
      await tester.pumpAndSettle();
      expect(await store.watchPets().first, hasLength(1));
      await tester.tap(find.byTooltip('Sil'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sil'));
      await tester.pumpAndSettle();
      expect(await store.watchPets().first, isEmpty);
      expect(find.byType(HealthBookPage), findsOneWidget);
    });
  });
}
