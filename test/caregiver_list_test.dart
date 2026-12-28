import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petguardian/pages/caregiver_list.dart';

void main() {
  Future<List<String>> pump(
    WidgetTester tester,
    FakeFirebaseFirestore firestore,
  ) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CaregiverList(
          firestore: firestore,
          onCall: (name, phone) => calls.add('$name $phone'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets('says so when nobody is approved yet', (tester) async {
    await pump(tester, FakeFirebaseFirestore());
    expect(find.textContaining('Henüz onaylı bakıcı yok'), findsOneWidget);
  });

  testWidgets('lists approved caregivers and calls them', (tester) async {
    final firestore = FakeFirebaseFirestore();
    await firestore.collection('caregivers').add({
      'name': 'Ayşe',
      'city': 'İzmir',
      'phone': '05001112233',
    });
    final calls = await pump(tester, firestore);
    await tester.tap(find.byIcon(Icons.phone));
    expect(find.text('İzmir'), findsOneWidget);
    expect(calls, ['Ayşe 05001112233']);
  });
}
