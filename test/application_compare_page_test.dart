import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petguardian/pages/adoption_form.dart';
import 'package:petguardian/pages/application_compare_page.dart';

AdoptionApplication application(String id, String message, {String status = 'pending'}) =>
    AdoptionApplication(id: id, applicantUid: id, message: message, phone: '', status: status);

String guided(String home, {String reason = 'Bahçemiz geniş.'}) => AdoptionAnswers(
      home: home,
      otherPets: 'Yok',
      experience: 'Daha önce baktım',
      aloneHours: '4-8 saat',
      reason: reason,
    ).toMessage();

void main() {
  test('yönlendirmeli başvuru metni yanıtlara geri çevrilir', () {
    final parsed = AdoptionAnswers.tryParse(guided('Bahçeli ev', reason: 'Bir.\n\nEv: iki'))!;
    expect(parsed.home, 'Bahçeli ev');
    expect(parsed.aloneHours, '4-8 saat');
    expect(parsed.reason, 'Bir.\n\nEv: iki');
    expect(AdoptionAnswers.tryParse('Merhaba, çok istiyorum.'), isNull);
  });

  testWidgets('iki başvuru yan yana gelir, üçüncü seçilir ve onaylanır', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    var succeed = false;
    await tester.pumpWidget(MaterialApp(
      home: ApplicationComparePage(
        applications: [
          application('ayşe', guided('Bahçeli ev')),
          application('burak', guided('Apartman dairesi')),
          application('can', 'Merhaba, çok istiyorum.', status: 'declined'),
        ],
        loadName: (uid) async => uid == 'can' ? throw StateError('yok') : uid,
        onResolve: (id, status) async {
          calls.add('$id $status');
          return succeed;
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Bahçeli ev'), findsOneWidget);
    expect(find.text('Apartman dairesi'), findsOneWidget);
    // Diğer hayvan, deneyim, süre, açıklama ve telefon aynı
    expect(find.text('Aynı'), findsNWidgets(5));

    await tester.tap(find.text('3. başvuru'));
    await tester.pumpAndSettle();
    expect(find.text('Bahçeli ev'), findsNothing);
    expect(find.text('Merhaba, çok istiyorum.'), findsOneWidget);
    expect(find.text('Reddedildi'), findsOneWidget);

    await tester.tap(find.text('Onayla'));
    await tester.pumpAndSettle();
    expect(find.text('Onayla'), findsOneWidget, reason: 'kaydedilemeyen onay gösterilmez');
    succeed = true;
    await tester.tap(find.text('Onayla'));
    await tester.pumpAndSettle();
    expect(calls, ['burak approved', 'burak approved']);
    expect(find.text('Onaylandı'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
