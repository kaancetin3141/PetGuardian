import 'package:petguardian/pages/messages/message_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../stuff/app_network_image.dart';
import '../stuff/formatters.dart';
import '../stuff/lost_pet.dart';

class PetDetailPage extends StatefulWidget {
  final String petId;
  final String imagePath;

  const PetDetailPage({super.key, required this.petId, required this.imagePath});

  @override
  State<PetDetailPage> createState() => _PetDetailPageState();
}

class _PetDetailPageState extends State<PetDetailPage> {
  bool isFavorite = false;

  // Report / abuse-flag state.
  //
  // The report document lives at `reports/<petId>_<uid>`, so "one report per
  // user per pet" is enforced structurally by Firestore rather than by a
  // client-side check that could race. `_petTitle` / `_petOwnerUID` are
  // resolved from Firestore at report time so the moderator sees an accurate
  // listing reference (widget.imagePath is only the photo URL).
  bool _hasReported = false;
  bool _isSubmittingReport = false;

  // Adoption-application state.
  //
  // The application lives at `applications/<petId>_<uid>`, so "one
  // application per user per pet" is structural. An application can be
  // filed, then approved/declined by the owner or withdrawn by the
  // applicant; every transition is enforced by firestore.rules.
  bool _hasApplied = false;

  // Only the owner and applicants the owner approved may read this; it stays
  // empty for everyone else (see pets/{petId}/private in firestore.rules).
  String _ownerPhone = '';
  bool _isSubmittingApplication = false;

  // Listing-review state: reviews/<petId>_<uid>, one per user per pet,
  // immutable once filed.
  bool _hasReviewed = false;
  bool _isSubmittingReview = false;

  /// Reason choices offered in the report dialog.
  static const List<String> _reportReasons = [
    'Yanıltıcı veya sahte ilan',
    'Uygunsuz içerik',
    'Dolandırıcılık şüphesi',
    'Hayvana kötü muamele',
    'Diğer',
  ];

  @override
  void initState() {
    super.initState();
    loadFavoriteStatus();
    _loadReportStatus();
    _loadApplicationStatus();
    _loadReviewStatus();
    _loadOwnerPhone();
  }

  Future<void> _loadOwnerPhone() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('pets')
          .doc(widget.petId)
          .collection('private')
          .doc('contact')
          .get();
      final phone = doc.data()?['phone']?.toString() ?? '';
      if (mounted) setState(() => _ownerPhone = phone);
    } on FirebaseException catch (e) {
      // permission-denied is the normal answer before an approval.
      debugPrint('İletişim bilgisi okunamadı: ${e.code}');
    }
  }

  /// Checks whether the signed-in user already applied for this pet, so the
  /// apply action renders in its resolved (already-applied) state.
  Future<void> _loadApplicationStatus() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final doc = await FirebaseFirestore.instance
        .collection('applications')
        .doc('${widget.petId}_${user.uid}')
        .get();
    if (mounted) {
      setState(() => _hasApplied = doc.exists);
    }
  }

  /// Checks whether the signed-in user already filed a report for this pet, so
  /// the flag action can render in its resolved (already-reported) state.
  Future<void> _loadReportStatus() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final doc = await FirebaseFirestore.instance
        .collection('reports')
        .doc('${widget.petId}_${user.uid}')
        .get();
    if (mounted) {
      setState(() => _hasReported = doc.exists);
    }
  }

  /// Opens the report reason picker and, on confirm, submits the report.
  Future<void> _openReportDialog() async {
    String? chosenReason;
    final detailsController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('İlanı Bildir'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Bu ilanı neden bildiriyorsunuz?'),
                const SizedBox(height: 8),
                // `RadioGroup` owns the selected value so the tiles do not use
                // the deprecated `groupValue` / `onChanged` pair.
                RadioGroup<String>(
                  groupValue: chosenReason,
                  onChanged: (value) =>
                      setDialogState(() => chosenReason = value),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _reportReasons
                        .map(
                          (reason) => RadioListTile<String>(
                            title: Text(reason),
                            value: reason,
                            dense: true,
                          ),
                        )
                        .toList(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: detailsController,
                  maxLength: 1000,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Ek detay (opsiyonel)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: chosenReason == null
                  ? null
                  : () => Navigator.of(dialogContext).pop(true),
              child: const Text('Gönder'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && chosenReason != null) {
      await _submitReport(chosenReason!, detailsController.text);
    }
    detailsController.dispose();
  }

  /// Shares the listing as plain text. share_plus opens the platform share
  /// sheet on Android/iOS and the Web Share API on web; browsers without
  /// Web Share support fall back to copying the text to the clipboard.
  Future<void> _shareListing({
    required String title,
    required String kinds,
    String? lostText,
  }) async {
    final text = lostText ??
        'PetGuardian ilanı: $title'
            '${kinds.isNotEmpty && kinds != 'Bilgi yok' ? ' ($kinds)' : ''} '
            '— PetGuardian uygulamasından detaylara bakabilirsiniz.';
    try {
      await SharePlus.instance.share(ShareParams(text: text));
    } catch (e) {
      debugPrint('Paylaşım açılamadı, metin panoya kopyalanıyor: $e');
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('İlan metni panoya kopyalandı.')),
      );
    }
  }

  /// Marks this lost-pet notice as found, or puts it back on the feed.
  Future<void> _setFound(bool found) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await FirebaseFirestore.instance
          .collection('pets')
          .doc(widget.petId)
          .update({LostPet.foundField: found});
      if (!mounted) return;
      setState(() {});
      messenger.showSnackBar(SnackBar(
        content: Text(found
            ? 'Çok sevindik! İlan artık ana sayfada görünmüyor.'
            : 'İlan yeniden yayında.'),
      ));
    } catch (e) {
      debugPrint('Kayıp ilanı güncellenemedi: $e');
      messenger.showSnackBar(
        const SnackBar(content: Text('İlan güncellenemedi. Tekrar deneyin.')),
      );
    }
  }

  /// Writes a single abuse report against this listing.
  Future<void> _submitReport(String reason, String details) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showReportSnack('İlanı bildirmek için oturum açmalısınız.', ok: false);
      return;
    }
    setState(() => _isSubmittingReport = true);
    try {
      // Resolve the real title and owner so the moderator triage copy is
      // accurate without a second read.
      final petDoc = await FirebaseFirestore.instance
          .collection('pets')
          .doc(widget.petId)
          .get();
      final data = petDoc.data();
      final title = data?['title']?.toString() ?? '';
      final ownerUID = data?['userUID']?.toString() ?? '';

      await FirebaseFirestore.instance
          .collection('reports')
          .doc('${widget.petId}_${user.uid}')
          .set({
        'petId': widget.petId,
        'reporterUID': user.uid,
        'reason': reason,
        'details': details.trim(),
        'status': 'open',
        'createdAt': DateTime.now().toUtc(),
        'petTitle': title,
        'ownerUID': ownerUID,
      });
      if (mounted) {
        setState(() => _hasReported = true);
      }
      _showReportSnack('Bildiriminiz alındı. Teşekkürler.', ok: true);
    } catch (e) {
      debugPrint('Report failed: $e');
      _showReportSnack('Bildirim gönderilemedi. Lütfen tekrar deneyin.', ok: false);
    } finally {
      if (mounted) {
        setState(() => _isSubmittingReport = false);
      }
    }
  }

  void _showReportSnack(String message, {required bool ok}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: ok ? Colors.green : Colors.red,
      ),
    );
  }

  Future<void> loadFavoriteStatus() async {
    User? user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      String currentUserUID = user.uid;

      DocumentSnapshot<Map<String, dynamic>> docSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUserUID)
          .collection('favorites')
          .doc(widget.petId)
          .get();

      isFavorite = docSnapshot.exists;
      if (mounted) {
        setState(() {});
      }
    }
  }

  /// Adds or removes this pet from the signed-in user's favorites.
///
/// [pet] carries the fields that are denormalised into the favorite document.
/// The optimistic UI update is reverted if the write fails, so the toggle never
/// shows a state that Firestore does not have.
Future<bool> toggleFavoriteStatus(
  bool value, {
  required String serialNumber,
  required String imagePath,
  required String title,
  required String kinds,
}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;

    final favoriteRef = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('favorites')
        .doc(widget.petId);

    try {
      if (value) {
        await favoriteRef.set({
          'serialNumber': serialNumber,
          'imagePath': imagePath,
          'title': title,
          'Kinds': kinds,
          'timestamp': DateTime.now().toUtc(),
        });
      } else {
        await favoriteRef.delete();
      }
      return true;
    } catch (e) {
      debugPrint('Favori güncellenirken hata oluştu: $e');
      if (mounted) {
        // Revert: the toggle must not claim a change that was not persisted.
        setState(() => isFavorite = !value);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(value
                ? 'Favorilere eklenemedi.'
                : 'Favorilerden çıkarılamadı.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    }
  }



  /// Opens the adoption-application dialog and, on confirm, submits the
  /// application. [petTitle] / [ownerUID] come from the already-loaded pet
  /// document, so no second read is needed.
  Future<void> _openApplicationDialog({
    required String petTitle,
    required String ownerUID,
  }) async {
    final messageController = TextEditingController();
    final phoneController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Sahiplenme Başvurusu'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$petTitle için sahiplendirme başvurusu gönderin. '
                  'İlan sahibi başvurunuzu onaylayabilir veya reddedebilir.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: messageController,
                  maxLength: 1000,
                  maxLines: 4,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Neden uygun bir yuva olursunuz?',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  maxLength: 11,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(11),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Telefon (opsiyonel)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: messageController.text.trim().isEmpty
                  ? null
                  : () => Navigator.of(dialogContext).pop(true),
              child: const Text('Başvuruyu Gönder'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;
    await _submitApplication(
      message: messageController.text.trim(),
      phone: phoneController.text.trim(),
      petTitle: petTitle,
      ownerUID: ownerUID,
    );
  }

  Future<void> _submitApplication({
    required String message,
    required String phone,
    required String petTitle,
    required String ownerUID,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _isSubmittingApplication) return;
    setState(() => _isSubmittingApplication = true);
    try {
      await FirebaseFirestore.instance
          .collection('applications')
          .doc('${widget.petId}_${user.uid}')
          .set({
        'petId': widget.petId,
        'applicantUID': user.uid,
        'ownerUID': ownerUID,
        'petTitle': petTitle,
        'message': message,
        if (phone.isNotEmpty) 'phone': phone,
        'status': 'pending',
        'createdAt': DateTime.now().toUtc(),
      });
      if (mounted) {
        setState(() => _hasApplied = true);
      }
      _showReportSnack('Başvurunuz iletildi. İlan sahibi inceleyecek.', ok: true);
    } catch (e) {
      debugPrint('Başvuru gönderilemedi: $e');
      _showReportSnack('Başvuru gönderilemedi. Lütfen tekrar deneyin.', ok: false);
    } finally {
      if (mounted) {
        setState(() => _isSubmittingApplication = false);
      }
    }
  }

  /// Owner view: every application filed for this pet, newest first, with
  /// approve/decline actions on pending ones.
  void _openApplicationsSheet(String petId) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('applications')
                .where('petId', isEqualTo: petId)
                // The rules only allow a query that is limited to the owner's
                // own applications.
                .where(
                  'ownerUID',
                  isEqualTo: FirebaseAuth.instance.currentUser?.uid,
                )
                .orderBy('createdAt', descending: true)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final docs = snapshot.data?.docs ?? const [];
              return SizedBox(
                height: 480,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Başvurular (${docs.length})',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    Expanded(
                      child: docs.isEmpty
                          ? Center(
                              child: Text(
                                'Henüz başvuru yok.',
                                style: TextStyle(color: scheme.onSurfaceVariant),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              itemCount: docs.length,
                              itemBuilder: (context, i) {
                                final d = docs[i].data();
                                final status = d['status']?.toString() ?? 'pending';
                                final message = d['message']?.toString() ?? '';
                                final phone = d['phone']?.toString() ?? '';
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                message,
                                                maxLines: 3,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            _applicationStatusChip(status, scheme),
                                          ],
                                        ),
                                        if (phone.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Row(
                                            children: [
                                              Icon(
                                                Icons.phone,
                                                size: 14,
                                                color: scheme.primary,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                phone,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: scheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                        if (status == 'pending') ...[
                                          const SizedBox(height: 10),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.end,
                                            children: [
                                              TextButton.icon(
                                                onPressed: () =>
                                                    _resolveApplication(
                                                  docs[i].id,
                                                  'declined',
                                                ),
                                                icon: const Icon(Icons.close),
                                                label: const Text('Reddet'),
                                              ),
                                              const SizedBox(width: 8),
                                              FilledButton.icon(
                                                onPressed: () =>
                                                    _resolveApplication(
                                                  docs[i].id,
                                                  'approved',
                                                ),
                                                icon: const Icon(Icons.check),
                                                label: const Text('Onayla'),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _resolveApplication(String docId, String status) async {
    try {
      await FirebaseFirestore.instance
          .collection('applications')
          .doc(docId)
          .update({
        'status': status,
        'resolvedAt': DateTime.now().toUtc(),
        'resolvedBy': FirebaseAuth.instance.currentUser?.uid ?? '',
      });
      _showReportSnack(
        status == 'approved' ? 'Başvuru onaylandı.' : 'Başvuru reddedildi.',
        ok: true,
      );
    } catch (e) {
      debugPrint('Başvuru güncellenemedi: $e');
      _showReportSnack('Başvuru güncellenemedi.', ok: false);
    }
  }

  Widget _applicationStatusChip(String status, ColorScheme scheme) {
    final (String label, Color bg, Color fg) = switch (status) {
      'pending' => ('Bekliyor', scheme.tertiaryContainer, scheme.onTertiaryContainer),
      'approved' => ('Onaylandı', scheme.primaryContainer, scheme.onPrimaryContainer),
      'declined' => ('Reddedildi', scheme.errorContainer, scheme.onErrorContainer),
      'withdrawn' => ('Geri çekildi', scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
      _ => (status, scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, color: fg),
      ),
    );
  }

  /// Checks whether the signed-in user already reviewed this pet, so the
  /// review action renders in its resolved (already-reviewed) state.
  Future<void> _loadReviewStatus() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final doc = await FirebaseFirestore.instance
        .collection('reviews')
        .doc('${widget.petId}_${user.uid}')
        .get();
    if (mounted) {
      setState(() => _hasReviewed = doc.exists);
    }
  }

  /// Opens the review dialog (star picker + optional comment) and, on
  /// confirm, files the review.
  Future<void> _openReviewDialog({
    required String petTitle,
    required String ownerUID,
  }) async {
    int selectedRating = 0;
    final commentController = TextEditingController();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Değerlendirme'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$petTitle için puan verin:'),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 1; i <= 5; i++)
                      IconButton(
                        icon: Icon(
                          i <= selectedRating ? Icons.star : Icons.star_border,
                          color: Colors.amber,
                          size: 32,
                        ),
                        onPressed: () =>
                            setDialogState(() => selectedRating = i),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: commentController,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Yorum (opsiyonel)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: selectedRating == 0
                  ? null
                  : () => Navigator.of(dialogContext).pop(true),
              child: const Text('Gönder'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;
    await _submitReview(
      rating: selectedRating,
      comment: commentController.text.trim(),
      ownerUID: ownerUID,
      petTitle: petTitle,
    );
  }

  Future<void> _submitReview({
    required int rating,
    required String comment,
    required String ownerUID,
    required String petTitle,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _isSubmittingReview) return;
    setState(() => _isSubmittingReview = true);
    try {
      // Resolve the reviewer's display name once so review lists render
      // without reading every author profile.
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      final authorName = userDoc.data()?['fullName']?.toString() ??
          (user.email ?? 'Kullanıcı');

      await FirebaseFirestore.instance
          .collection('reviews')
          .doc('${widget.petId}_${user.uid}')
          .set({
        'petId': widget.petId,
        'authorUID': user.uid,
        'authorName': authorName,
        'ownerUID': ownerUID,
        'petTitle': petTitle,
        'rating': rating,
        'comment': comment,
        'createdAt': DateTime.now().toUtc(),
      });
      if (mounted) {
        setState(() => _hasReviewed = true);
      }
      _showReportSnack('Değerlendirmeniz kaydedildi. Teşekkürler!', ok: true);
    } catch (e) {
      debugPrint('Değerlendirme gönderilemedi: $e');
      _showReportSnack('Değerlendirme gönderilemedi.', ok: false);
    } finally {
      if (mounted) {
        setState(() => _isSubmittingReview = false);
      }
    }
  }

  /// Every review filed for this pet, newest first.
  void _openReviewsSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final scheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: SizedBox(
            height: 480,
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('reviews')
                  .where('petId', isEqualTo: widget.petId)
                  .limit(20)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final docs = snapshot.data?.docs ?? const [];
                if (docs.isEmpty) {
                  return Center(
                    child: Text(
                      'Henüz değerlendirme yok.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final data = docs[i].data();
                    final name = data['authorName']?.toString() ?? 'Kullanıcı';
                    final rating = (data['rating'] as num?)?.toInt() ?? 0;
                    final comment = data['comment']?.toString() ?? '';
                    final created =
                        (data['createdAt'] as Timestamp?)?.toDate();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                ),
                                _starRow(rating),
                              ],
                            ),
                            if (comment.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                comment,
                                style: TextStyle(color: scheme.onSurface),
                              ),
                            ],
                            const SizedBox(height: 6),
                            Text(
                              created == null
                                  ? ''
                                  : AppFormatters.relativeTimestamp(created),
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }

  /// Compact review preview inside the info column: count + average + the
  /// two latest reviews, with a sheet link for the rest.
  Widget _buildReviewsSection() {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('reviews')
          .where('petId', isEqualTo: widget.petId)
          .limit(25)
          .snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const [];
        final ratings = docs
            .map((d) => (d.data()['rating'] as num?)?.toDouble())
            .whereType<double>()
            .toList();
        final avg = ratings.isEmpty
            ? 0.0
            : ratings.reduce((a, b) => a + b) / ratings.length;

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.reviews, size: 18, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    'Değerlendirmeler (${docs.length})',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                  const Spacer(),
                  if (avg > 0)
                    Text(
                      '★ ${avg.toStringAsFixed(1)}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Colors.amber[800],
                      ),
                    ),
                ],
              ),
              if (docs.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Henüz değerlendirme yok.',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else ...[
                const SizedBox(height: 8),
                for (final doc in docs.take(2))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                doc.data()['authorName']?.toString() ??
                                    'Kullanıcı',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                ),
                              ),
                              if ((doc.data()['comment']?.toString() ?? '')
                                  .isNotEmpty)
                                Text(
                                  doc.data()['comment']!.toString(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _starRow(
                          (doc.data()['rating'] as num?)?.toInt() ?? 0,
                        ),
                      ],
                    ),
                  ),
                TextButton(
                  onPressed: _openReviewsSheet,
                  child: const Text('Tümünü Gör'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _starRow(int rating, {double size = 14}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            i <= rating ? Icons.star : Icons.star_border,
            size: size,
            color: Colors.amber,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance.collection('pets').doc(widget.petId).get(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              flexibleSpace: Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.pets,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Evcil Hayvan Bilgileri',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(width: 8),
                      Icon(
                        Icons.pets,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
              leading: Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  color: Theme.of(context).colorScheme.onPrimary,
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                ),
              ),
            ),
            body: const Center(
              child: CircularProgressIndicator(),
            ),
          );
        } else if (!snapshot.hasData || snapshot.data!.data() == null) {
          return Scaffold(
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              flexibleSpace: Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.pets,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Evcil Hayvan Bilgileri',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(width: 8),
                      Icon(
                        Icons.pets,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
              leading: Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  color: Theme.of(context).colorScheme.onPrimary,
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                ),
              ),
            ),
            body: const Center(
              child: Text('Hayvan bilgisi bulunamadı.'),
            ),
          );
        } else {
          var data = snapshot.data!.data()!;
          final isLost = LostPet.isLost(data);
          final isFound = LostPet.isFound(data);
          String serialNumber = data['serialNumber']?.toString() ?? 'Bilgi yok';
          String age = data['age']?.toString() ?? 'Bilgi yok';
          String recipientUID = data['userUID']?.toString() ?? 'Bilgi yok';
          String imagePath = data['imagePath']?.toString() ?? 'Bilgi yok';
          String title = data['title']?.toString() ?? 'Bilgi yok';
          String gender = data['gender']?.toString() ?? 'Bilgi yok';
          String type = data['type']?.toString() ?? 'Bilgi yok';
          String kinds = data['Kinds']?.toString() ??
              'Bilgi yok'; // Tür alın
          String adoption = data['adoption']?.toString() ??
              'Bilgi yok'; // SAhiplendirme durumun alın
          String chip = data['chip']?.toString() ??
              'Bilgi yok'; // çip numarasını alın
          String vaccine = data['vaccine']?.toString() ??
              'Bilgi yok'; // aşı numarasını alın
          // Extract placemark data
          var placemarkData = data['placemark'] as Map<String, dynamic>?;
          String locality = placemarkData?['locality']?.toString() ?? 'Bilgi yok';
          String administrativeArea = placemarkData?['administrativeArea']?.toString() ?? 'Bilgi yok';
          String country = placemarkData?['country']?.toString() ?? 'Bilgi yok';

          return Scaffold(
            appBar: AppBar(
              // Three actions share the bar, so the title has to be short.
              title: Text(
                isLost ? 'Kayıp İlanı' : 'İlan',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
              leading: Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  color: Theme.of(context).colorScheme.onPrimary,
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                ),
              ),
              actions: [
                IconButton(
                  tooltip: 'İlanı Paylaş',
                  icon: Icon(
                    Icons.share,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  onPressed: () => _shareListing(
                    title: title,
                    kinds: kinds,
                    lostText: isLost && !isFound ? LostPet.shareText(data) : null,
                  ),
                ),
                IconButton(
                  icon: AnimatedScale(
                    // Little "pop" when the heart fills; settles back when it
                    // empties. Keyed by state so the scale re-runs each toggle.
                    key: ValueKey<bool>(isFavorite),
                    scale: isFavorite ? 1.2 : 1.0,
                    duration: const Duration(milliseconds: 220),
                    curve: isFavorite ? Curves.easeOutBack : Curves.easeOut,
                    child: Icon(
                      isFavorite
                          ? Icons.favorite
                          : Icons.favorite_border,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  onPressed: () async {
                    final newValue = !isFavorite;
                    setState(() {
                      isFavorite = newValue;
                    });
                    // Single source of truth: this writes the favorite once.
                    // A failure reverts the optimistic update.
                    await toggleFavoriteStatus(
                      newValue,
                      serialNumber: serialNumber,
                      imagePath: imagePath,
                      title: title,
                      kinds: kinds,
                    );
                  },
                ),
                IconButton(
                  tooltip: _hasReported
                      ? 'Bu ilanı bildirdiniz'
                      : 'İlanı bildir',
                  icon: Icon(
                    _hasReported ? Icons.flag : Icons.flag_outlined,
                    color: _hasReported
                        ? Colors.red
                        : Theme.of(context).colorScheme.primary,
                  ),
                  onPressed: _hasReported || _isSubmittingReport
                      ? null
                      : _openReportDialog,
                ),
              ],

              centerTitle: true,
              backgroundColor: Colors.transparent,
              elevation: 0,
            ),
            // Scrolls: photo, facts, health and actions do not fit on a phone.
            body: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [

                    if (isLost)
                      _LostBanner(
                        text: isFound ? 'Bulundu' : LostPet.describe(data),
                        note: data['note']?.toString() ?? '',
                        found: isFound,
                      ),
                    _buildInfoItem('Seri Numarası', serialNumber),
                    Container(
                      width: 200,
                      height: 200,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      ),
                      child: Hero(
                        // Same tag as the feed thumbnail: the photo grows
                        // out of the tapped card instead of popping in.
                        tag: 'pet-image-${widget.petId}',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: AppNetworkImage(
                            url: imagePath,
                            fit: BoxFit.fitHeight,
                          ),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.location_on, color: Theme.of(context).colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          '$locality $administrativeArea $country',
                          style: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),),
                    const SizedBox(height: 16),
                    _buildInfoItem('Yaş', age),
                    _buildInfoItem('Cinsiyet', gender),
                    _buildInfoItem('Tür', type),
                    FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      // Fetch the user's data using recipientUID
                      future: FirebaseFirestore.instance.collection('users').doc(recipientUID).get(),
                      builder: (context, userSnapshot) {
                        if (userSnapshot.connectionState == ConnectionState.waiting) {
                          return const CircularProgressIndicator();
                        } else if (userSnapshot.hasError) {
                          return const Text('Kullanıcı verileri alınırken bir hata oluştu.');
                        } else if (!userSnapshot.hasData || userSnapshot.data!.data() == null) {
                          return const Text('Kullanıcı verileri bulunamadı.');
                        } else {
                          var userData = userSnapshot.data!.data()!;
                          String ownerFullName = userData['fullName']?.toString() ?? 'Bilgi yok';

                          return _buildInfoItem('Hayvan Sahibi', ownerFullName);
                        }
                      },
                    ),
                    _buildInfoItem(
                      'Telefon Numarası',
                      _ownerPhone.isEmpty
                          ? isLost
                              ? 'Mesaj göndererek ulaşın'
                              : 'Başvurunuz onaylanınca görünür'
                          : _ownerPhone,
                    ),
                    _buildInfoItem('Hayvan Türü', kinds),
                    const SizedBox(height: 12),
                    _buildHealthSection(
                      adoption: adoption,
                      chip: chip,
                      vaccine: vaccine,
                    ),
                    if (!isLost) ...[
                      const SizedBox(height: 12),
                      _buildReviewsSection(),
                    ],
                    const SizedBox(height: 16),
                    if (_ownerPhone.isNotEmpty) ElevatedButton(
                      onPressed: () async {
                        final call = Uri(scheme: 'tel', path: _ownerPhone);
                        var launched = false;
                        try {
                          launched = await launchUrl(call);
                        } catch (e) {
                          debugPrint('Arama başlatılamadı: $e');
                        }

                        if (launched || !context.mounted) return;
                        // Throwing here used to crash the screen; show the number
                        // so the user can still dial it manually.
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Arama uygulaması açılamadı. Numara: $_ownerPhone'),
                            backgroundColor: Colors.red,
                          ),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.onPrimary,
                        backgroundColor: Theme.of(context).colorScheme.primary,
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.call),
                          SizedBox(width: 8),
                          Text('Ara'),
                        ],
                      ),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        // Giriş yapan kullanıcının UID'sini alın
                        User? user = FirebaseAuth.instance.currentUser;
                        String currentUserUID = user?.uid ?? ''; // UID veya boş bir değer

                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => MessagePage(
                              recipientUID: recipientUID,
                              currentUserUID: currentUserUID,
                            ),
                          ),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.onPrimary,
                        backgroundColor: Theme.of(context).colorScheme.primary,
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.message),
                          SizedBox(width: 8),
                          Text('Mesaj Gönder'),
                        ],
                      ),
                    ),
                    if (isLost) ...[
                      // Nothing to adopt or to review on a lost-pet notice.
                      if (recipientUID ==
                          FirebaseAuth.instance.currentUser?.uid) ...[
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => _setFound(!isFound),
                          icon: Icon(isFound ? Icons.replay : Icons.check),
                          label: Text(isFound
                              ? 'Yeniden yayına al'
                              : 'Bulundu olarak işaretle'),
                        ),
                      ],
                    ] else if (recipientUID !=
                        (FirebaseAuth.instance.currentUser?.uid ?? '')) ...[
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _hasApplied || _isSubmittingApplication
                            ? null
                            : () => _openApplicationDialog(
                                  petTitle: title,
                                  ownerUID: recipientUID,
                                ),
                        icon: Icon(
                          _hasApplied
                              ? Icons.check_circle
                              : Icons.volunteer_activism,
                        ),
                        label: Text(
                          _hasApplied
                              ? 'Başvurunuz Alındı'
                              : 'Sahiplenmek İstiyorum',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: _hasReviewed || _isSubmittingReview
                            ? null
                            : () => _openReviewDialog(
                                  petTitle: title,
                                  ownerUID: recipientUID,
                                ),
                        icon: Icon(
                          _hasReviewed ? Icons.rate_review : Icons.star_outline,
                        ),
                        label: Text(
                          _hasReviewed ? 'Değerlendirdiniz' : 'Değerlendir',
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: () => _openApplicationsSheet(widget.petId),
                        icon: const Icon(Icons.group),
                        label: const Text('Başvurular'),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _openReviewsSheet,
                        icon: const Icon(Icons.rate_review),
                        label: const Text('Değerlendirmeler'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }
      },
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          '$label:',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: const TextStyle(fontSize: 16),
        ),
      ],
    );
  }

  /// Health & record section of the detail page: vaccine, chip and adoption
  /// history rendered as status tiles instead of three plain text rows.
  Widget _buildHealthSection({
    required String adoption,
    required String chip,
    required String vaccine,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.health_and_safety, size: 18, color: scheme.primary),
              const SizedBox(width: 6),
              Text(
                'Sağlık & Kayıt Durumu',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildHealthTile(
            icon: Icons.vaccines,
            label: 'Aşı',
            value: vaccine,
          ),
          const SizedBox(height: 8),
          _buildHealthTile(
            icon: Icons.qr_code_2,
            label: 'Çip',
            value: chip,
          ),
          const SizedBox(height: 8),
          _buildHealthTile(
            icon: Icons.volunteer_activism,
            label: 'Sahiplendirme',
            value: adoption,
          ),
        ],
      ),
    );
  }

  Widget _buildHealthTile({
    required IconData icon,
    required String label,
    required String value,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final (Color badgeBg, Color badgeFg, IconData badgeIcon) =
        _healthStatus(value, scheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 22, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: badgeBg,
              shape: BoxShape.circle,
            ),
            child: Icon(badgeIcon, size: 14, color: badgeFg),
          ),
        ],
      ),
    );
  }

  /// Maps a stored health value onto a status badge. Accepts both the values
  /// the current form writes (Aşıları Tam / Çip Takılı / Daha Önce
  /// Sahiplendirilmedi …) and looser legacy values like Var/Yok, falling back
  /// to a neutral "unknown" badge for anything unrecognized.
  (Color, Color, IconData) _healthStatus(String value, ColorScheme scheme) {
    final v = value.toLowerCase();
    final isGood = v.contains('tam') ||
        (v.contains('tak') && !v.contains('değil') && !v.contains('degil')) ||
        v.contains('sahiplendirilmedi') ||
        v.contains('var');
    final isWarn = (v.contains('tak') &&
            (v.contains('değil') || v.contains('degil'))) ||
        v.contains('eksik') ||
        v.contains('yok');
    if (isGood && !isWarn) {
      return (scheme.primaryContainer, scheme.onPrimaryContainer, Icons.check_circle);
    }
    if (isWarn) {
      return (scheme.errorContainer, scheme.onErrorContainer, Icons.warning_amber_rounded);
    }
    return (
      scheme.surfaceContainerHighest,
      scheme.onSurfaceVariant,
      Icons.help_outline
    );
  }
}

/// Headline of a lost-pet notice.
class _LostBanner extends StatelessWidget {
  const _LostBanner({
    required this.text,
    required this.note,
    required this.found,
  });

  final String text;
  final String note;
  final bool found;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = found ? scheme.onSecondaryContainer : scheme.onErrorContainer;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: found ? scheme.secondaryContainer : scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: ink,
            ),
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(note, textAlign: TextAlign.center, style: TextStyle(color: ink)),
          ],
        ],
      ),
    );
  }
}
