import 'package:flutter/material.dart';

import 'adoption_form.dart';

/// Bir ilana gelen başvurunun karşılaştırmada kullanılan alanları.
class AdoptionApplication {
  const AdoptionApplication({
    required this.id,
    required this.applicantUid,
    required this.message,
    required this.phone,
    required this.status,
  });

  factory AdoptionApplication.fromData(String id, Map<String, dynamic> data) =>
      AdoptionApplication(
        id: id,
        applicantUid: data['applicantUID']?.toString() ?? '',
        message: data['message']?.toString() ?? '',
        phone: data['phone']?.toString() ?? '',
        status: data['status']?.toString() ?? 'pending',
      );

  final String id;
  final String applicantUid;
  final String message;
  final String phone;
  final String status;
}

class ApplicationStatusChip extends StatelessWidget {
  const ApplicationStatusChip(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
      child: Text(label, style: TextStyle(fontSize: 11, color: fg)),
    );
  }
}

/// İki başvurunun yanıtlarını soru soru yan yana gösterir. Puan vermez ve
/// sıralamaz: karar ilan sahibinindir.
class ApplicationComparePage extends StatefulWidget {
  const ApplicationComparePage({
    super.key,
    required this.applications,
    required this.loadName,
    required this.onResolve,
  });

  final List<AdoptionApplication> applications;
  final Future<String> Function(String uid) loadName;
  final Future<bool> Function(String id, String status) onResolve;

  @override
  State<ApplicationComparePage> createState() => _ApplicationComparePageState();
}

class _ApplicationComparePageState extends State<ApplicationComparePage> {
  final Map<String, String> _names = {};
  late final Map<String, String> _status = {
    for (final a in widget.applications) a.id: a.status,
  };
  late List<int> _selected = [0, 1];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final a in widget.applications) {
      widget.loadName(a.applicantUid).then((name) {
        if (mounted && name.isNotEmpty) setState(() => _names[a.id] = name);
      }).catchError((Object e) {
        // İsim okunamazsa sıra numarası kalır.
        debugPrint('Başvuran adı okunamadı: $e');
      });
    }
  }

  String _name(int i) =>
      _names[widget.applications[i].id] ?? '${i + 1}. başvuru';

  /// Seçilen başvuru, daha önce seçilmiş olanın yerine geçer.
  void _select(int i) {
    if (_selected.contains(i)) return;
    setState(() => _selected = [_selected.last, i]);
  }

  Future<void> _resolve(String id, String status) async {
    setState(() => _saving = true);
    final saved = await widget.onResolve(id, status);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (saved) _status[id] = status;
    });
  }

  Widget _pair(Widget Function(int i) cell) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: cell(_selected[0])),
            const SizedBox(width: 12),
            Expanded(child: cell(_selected[1])),
          ],
        ),
      );

  Widget _section(IconData icon, String title, List<String> values) {
    final scheme = Theme.of(context).colorScheme;
    final same = values[0] == values[1];
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              if (same)
                Text('Aynı', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 8),
          _pair(
            (i) => Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(values[_selected.indexOf(i)]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actions(int i) {
    final id = widget.applications[i].id;
    if (_status[id] != 'pending') {
      return Center(child: ApplicationStatusChip(_status[id]!));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          onPressed: _saving ? null : () => _resolve(id, 'approved'),
          child: Text('Onayla', semanticsLabel: '${_name(i)} başvurusunu onayla'),
        ),
        TextButton(
          onPressed: _saving ? null : () => _resolve(id, 'declined'),
          child: Text('Reddet', semanticsLabel: '${_name(i)} başvurusunu reddet'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final applications = widget.applications;
    final answers = [
      for (final i in _selected) AdoptionAnswers.tryParse(applications[i].message),
    ];
    List<String> values(String Function(AdoptionAnswers a) read) =>
        [for (final a in answers) a == null ? 'Belirtilmemiş' : read(a)];

    return Scaffold(
      appBar: AppBar(title: const Text('Başvuruları karşılaştır')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (applications.length > 2) ...[
              const Text('Karşılaştırmak istediğiniz iki başvuruya dokunun.'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (var i = 0; i < applications.length; i++)
                    FilterChip(
                      label: Text(_name(i)),
                      selected: _selected.contains(i),
                      onSelected: (_) => _select(i),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            _pair(
              (i) => Text(
                _name(i),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            _section(Icons.home_outlined, 'Nerede yaşayacak?', values((a) => a.home)),
            _section(Icons.pets, 'Evdeki diğer hayvanlar', values((a) => a.otherPets)),
            _section(Icons.school_outlined, 'Deneyim', values((a) => a.experience)),
            _section(Icons.schedule, 'Günde yalnız kalacağı süre', values((a) => a.aloneHours)),
            _section(Icons.notes, 'Açıklama', [
              for (final (n, i) in _selected.indexed) answers[n]?.reason ?? applications[i].message,
            ]),
            _section(Icons.phone_outlined, 'Telefon', [
              for (final i in _selected)
                applications[i].phone.isEmpty ? 'Belirtilmemiş' : applications[i].phone,
            ]),
            const SizedBox(height: 24),
            _pair(_actions),
          ],
        ),
      ),
    );
  }
}
