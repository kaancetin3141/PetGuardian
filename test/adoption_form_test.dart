import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petguardian/pages/adoption_form.dart';

void main() {
  test('en uzun yanıtlar bile kuralların 1000 karakter sınırına sığar', () {
    final message = AdoptionAnswers(
      home: 'Çiftlik veya köy evi',
      otherPets: 'Kedi ve köpek var',
      experience: 'İlk kez bakacağım',
      aloneHours: '8 saatten fazla',
      reason: 'a' * AdoptionAnswers.maxReason,
    ).toMessage();
    expect(message.length, lessThanOrEqualTo(1000));
    expect(message, startsWith('Ev: Çiftlik veya köy evi\n'));
  });

  testWidgets('bütün sorular yanıtlanmadan gönderilemez', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AdoptionAnswers? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showDialog<AdoptionAnswers>(
            context: context,
            builder: (_) => const AdoptionFormDialog(petTitle: 'Pamuk'),
          ),
          child: const Text('aç'),
        ),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();

    bool enabled() =>
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed != null;
    Future<void> pick(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.pumpAndSettle();
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await pick('Bahçeli ev');
    await pick('Yok');
    await pick('Daha önce baktım');
    await tester.enterText(find.byType(TextField).first, 'Bahçemiz geniş.');
    await tester.pumpAndSettle();
    expect(enabled(), isFalse);
    await pick('4-8 saat');
    expect(enabled(), isTrue);
    await tester.tap(find.text('Başvuruyu Gönder'));
    await tester.pumpAndSettle();
    expect(result!.toMessage(), contains('Günde yalnız kalacağı süre: 4-8 saat'));
    expect(result!.toMessage(), endsWith('Bahçemiz geniş.'));
  });
}
