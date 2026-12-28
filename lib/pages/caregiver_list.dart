import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Caregivers approved by an admin. Only an admin can write this collection;
/// each document has `name`, `city`, `about` and `phone`.
class CaregiverList extends StatefulWidget {
  final void Function(String name, String phone) onCall;

  /// Injectable for tests; defaults to the ambient Firestore instance.
  final FirebaseFirestore? firestore;

  const CaregiverList({super.key, required this.onCall, this.firestore});

  @override
  State<CaregiverList> createState() => _CaregiverListState();
}

class _CaregiverListState extends State<CaregiverList> {
  late final Future<QuerySnapshot<Map<String, dynamic>>> _caregivers =
      (widget.firestore ?? FirebaseFirestore.instance)
          .collection('caregivers')
          .orderBy('name')
          .get();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _caregivers,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const _Message('Bakıcılar yüklenemedi. Daha sonra tekrar deneyin.');
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: CircularProgressIndicator(),
          );
        }
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) {
          return const _Message(
            'Henüz onaylı bakıcı yok. Bakıcı olmak istersen menüdeki '
            '"Bakıcı ol" bölümünden başvurabilirsin.',
          );
        }
        return Column(
          children: [
            for (final doc in docs) _tile(doc.data()),
          ],
        );
      },
    );
  }

  Widget _tile(Map<String, dynamic> data) {
    String text(String key) => data[key]?.toString() ?? '';
    return ListTile(
      leading: const Icon(Icons.person),
      title: Text(text('name')),
      subtitle: Text(
        [text('city'), text('about')].where((s) => s.isNotEmpty).join('\n'),
      ),
      trailing: IconButton(
        tooltip: 'Ara',
        icon: const Icon(Icons.phone),
        onPressed: () => widget.onCall(text('name'), text('phone')),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;

  const _Message(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Text(text, textAlign: TextAlign.center),
    );
  }
}
