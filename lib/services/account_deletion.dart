import 'package:cloud_firestore/cloud_firestore.dart';

/// Deletes everything the user wrote, except orders and abuse reports, which
/// are kept as records. Safe to run again if a previous attempt stopped halfway.
///
/// [deleteFile] removes an uploaded file by its download URL.
Future<void> deleteAccountData(
  FirebaseFirestore db,
  String uid, {
  required Future<void> Function(String url) deleteFile,
}) async {
  Future<void> removeFile(Object? url) async {
    if (url is String && url.startsWith('http')) await deleteFile(url);
  }

  Future<void> removeAll(Query<Map<String, dynamic>> query) async {
    for (final doc in (await query.get()).docs) {
      await doc.reference.delete();
    }
  }

  final user = db.collection('users').doc(uid);

  for (final pet
      in (await db.collection('pets').where('userUID', isEqualTo: uid).get())
          .docs) {
    await removeFile(pet.data()['imagePath']);
    final batch = db.batch()
      ..delete(pet.reference.collection('private').doc('contact'))
      ..delete(pet.reference);
    await batch.commit();
  }
  for (final pet in (await db
          .collection('deleted_pets')
          .where('userUID', isEqualTo: uid)
          .get())
      .docs) {
    await removeFile(pet.data()['imagePath']);
    await pet.reference.delete();
  }

  final conversations = await db
      .collection('messages')
      .where('participants', arrayContains: uid)
      .get();
  for (final conversation in conversations.docs) {
    final sent = await conversation.reference
        .collection('chats')
        .where('senderUID', isEqualTo: uid)
        .get();
    for (final message in sent.docs) {
      await removeFile(message.data()['mediaUrl']);
      await message.reference.delete();
    }
    // The preview may quote a message that no longer exists.
    if (sent.docs.isNotEmpty) {
      await conversation.reference
          .update({'lastMessage': '', 'lastMessageType': 'text'});
    }
  }

  await removeAll(
      db.collection('applications').where('applicantUID', isEqualTo: uid));
  await removeAll(db.collection('reviews').where('authorUID', isEqualTo: uid));
  await removeAll(db.collection('blocks').where('blockerUID', isEqualTo: uid));
  await removeAll(
      db.collection('notifications').where('userId', isEqualTo: uid));
  await removeAll(user.collection('favorites'));

  await removeFile((await user.get()).data()?['photoURL']);
  await user.collection('private').doc('contact').delete();
  await user.collection('private').doc('fcm').delete();
  await user.delete();
}
