import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petguardian/services/account_deletion.dart';

void main() {
  test('removes what the user wrote and keeps everyone else\'s data', () async {
    final db = FakeFirebaseFirestore();
    Future<void> put(String path, Map<String, dynamic> data) =>
        db.doc(path).set(data);

    await put('users/me', {'photoURL': 'https://files/avatar'});
    await put('users/me/private/contact', {'phoneNumber': '1'});
    await put('users/me/private/fcm', {'token': 't'});
    await put('users/me/private/health_p', {'kind': 'health'});
    await put('users/me/favorites/p9', {'petId': 'p9'});
    await put('users/other', {'fullName': 'Other'});
    await put('pets/mine', {'userUID': 'me', 'imagePath': 'https://files/pet'});
    await put('pets/mine/private/contact', {'phone': '1'});
    await put('pets/theirs', {'userUID': 'other'});
    await put('deleted_pets/old', {'userUID': 'me', 'imagePath': ''});
    await put('messages/c', {
      'participants': ['me', 'other'],
      'lastMessage': 'hi',
    });
    await put('messages/c/chats/1',
        {'senderUID': 'me', 'mediaUrl': 'https://files/chat'});
    await put('messages/c/chats/2', {'senderUID': 'other'});
    await put('applications/a', {'applicantUID': 'me'});
    await put('reviews/r', {'authorUID': 'me'});
    await put('blocks/b', {'blockerUID': 'me'});
    await put('notifications/n', {'userId': 'me'});
    await put('orders/o', {'userUID': 'me'});

    final files = <String>[];
    await deleteAccountData(db, 'me', deleteFile: (url) async => files.add(url));

    for (final path in [
      'users/me',
      'users/me/private/contact',
      'users/me/private/fcm',
      'users/me/private/health_p',
      'users/me/favorites/p9',
      'pets/mine',
      'pets/mine/private/contact',
      'deleted_pets/old',
      'messages/c/chats/1',
      'applications/a',
      'reviews/r',
      'blocks/b',
      'notifications/n',
    ]) {
      expect((await db.doc(path).get()).exists, isFalse, reason: path);
    }
    for (final path in [
      'users/other',
      'pets/theirs',
      'messages/c/chats/2',
      'orders/o',
    ]) {
      expect((await db.doc(path).get()).exists, isTrue, reason: path);
    }
    expect((await db.doc('messages/c').get()).data()!['lastMessage'], '');
    expect(files, [
      'https://files/pet',
      'https://files/chat',
      'https://files/avatar',
    ]);
  });
}
