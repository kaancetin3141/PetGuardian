import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Başvurudaki yanıtlar. İlan sahibinin gördüğü tek metne çevrilir; böylece
/// veritabanı kuralları ve eski uygulama sürümleri değişmeden çalışır.
class AdoptionAnswers {
  const AdoptionAnswers({
    required this.home,
    required this.otherPets,
    required this.experience,
    required this.aloneHours,
    required this.reason,
    this.phone = '',
  });

  final String home;
  final String otherPets;
  final String experience;
  final String aloneHours;
  final String reason;
  final String phone;

  static const int maxReason = 700;

  String toMessage() => 'Ev: $home\n'
      'Evdeki diğer hayvanlar: $otherPets\n'
      'Deneyim: $experience\n'
      'Günde yalnız kalacağı süre: $aloneHours\n\n'
      '${reason.trim()}';

  /// [toMessage] metnini yanıtlara geri çevirir. Yönlendirmeli form gelmeden
  /// önce yazılmış serbest metinlerde null döner.
  static AdoptionAnswers? tryParse(String message) {
    final match = RegExp(
      r'^Ev: (.*)\nEvdeki diğer hayvanlar: (.*)\nDeneyim: (.*)\n'
      r'Günde yalnız kalacağı süre: (.*)\n\n([\s\S]*)$',
    ).firstMatch(message);
    if (match == null) return null;
    return AdoptionAnswers(
      home: match[1]!,
      otherPets: match[2]!,
      experience: match[3]!,
      aloneHours: match[4]!,
      reason: match[5]!,
    );
  }
}

const _homes = ['Apartman dairesi', 'Bahçeli ev', 'Çiftlik veya köy evi'];
const _pets = ['Yok', 'Kedi var', 'Köpek var', 'Kedi ve köpek var', 'Başka hayvan var'];
const _experiences = ['İlk kez bakacağım', 'Daha önce baktım', 'Şu an bakıyorum'];
const _hours = ['4 saatten az', '4-8 saat', '8 saatten fazla'];

/// Yönlendirmeli sahiplenme başvurusu. Gönderilirse yanıtları döndürür.
class AdoptionFormDialog extends StatefulWidget {
  const AdoptionFormDialog({super.key, required this.petTitle});

  final String petTitle;

  @override
  State<AdoptionFormDialog> createState() => _AdoptionFormDialogState();
}

class _AdoptionFormDialogState extends State<AdoptionFormDialog> {
  final _reason = TextEditingController();
  final _phone = TextEditingController();
  String? _home;
  String? _otherPets;
  String? _experience;
  String? _aloneHours;

  @override
  void dispose() {
    _reason.dispose();
    _phone.dispose();
    super.dispose();
  }

  bool get _complete =>
      _home != null &&
      _otherPets != null &&
      _experience != null &&
      _aloneHours != null &&
      _reason.text.trim().isNotEmpty;

  Widget _question(
    IconData icon,
    String title,
    List<String> options,
    String? selected,
    ValueChanged<String> onSelected,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final option in options)
                ChoiceChip(
                  label: Text(option),
                  selected: selected == option,
                  onSelected: (_) => setState(() => onSelected(option)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sahiplenme Başvurusu'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.petTitle} için birkaç kısa soru. Yanıtlarınızı yalnız ilan sahibi görür.',
              ),
              _question(Icons.home_outlined, 'Nerede yaşayacak?', _homes, _home,
                  (v) => _home = v),
              _question(Icons.pets, 'Evde başka hayvan var mı?', _pets, _otherPets,
                  (v) => _otherPets = v),
              _question(Icons.school_outlined, 'Deneyiminiz nedir?', _experiences,
                  _experience, (v) => _experience = v),
              _question(Icons.schedule, 'Günde ne kadar yalnız kalacak?', _hours,
                  _aloneHours, (v) => _aloneHours = v),
              const SizedBox(height: 20),
              TextField(
                controller: _reason,
                maxLength: AdoptionAnswers.maxReason,
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Neden uygun bir yuva olursunuz?',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                maxLength: 11,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Telefon (isteğe bağlı)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (!_complete)
                Text(
                  'Göndermek için dört soruyu ve açıklamayı doldurun.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: _complete
              ? () => Navigator.of(context).pop(
                    AdoptionAnswers(
                      home: _home!,
                      otherPets: _otherPets!,
                      experience: _experience!,
                      aloneHours: _aloneHours!,
                      reason: _reason.text,
                      phone: _phone.text.trim(),
                    ),
                  )
              : null,
          child: const Text('Başvuruyu Gönder'),
        ),
      ],
    );
  }
}
