import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../stuff/feed_filter.dart' show kFeedSpeciesOptions;
import 'pet_health.dart';
import 'weight_chart.dart';
import 'package:petguardian/stuff/art3d.dart';

String _formatDay(DateTime date) =>
    DateFormat('d MMMM yyyy', 'tr_TR').format(date);

/// Runs a write without blocking the screen: Firestore only answers once the
/// server has the data, which offline can take hours.
void _save(BuildContext context, Future<void> write) {
  final messenger = ScaffoldMessenger.of(context);
  unawaited(write.catchError((Object e) {
    debugPrint('Sağlık defteri kaydedilemedi: $e');
    messenger.showSnackBar(
      const SnackBar(content: Text('Kaydedilemedi. Tekrar deneyin.')),
    );
  }));
}

Future<bool> _confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    ) ??
    false;

/// The owner's own pets with everything that is due.
class HealthBookPage extends StatefulWidget {
  const HealthBookPage({super.key, required this.store});

  final PetHealthStore store;

  @override
  State<HealthBookPage> createState() => _HealthBookPageState();
}

class _HealthBookPageState extends State<HealthBookPage> {
  late final Stream<List<HealthPet>> _pets = widget.store.watchPets();

  void _open(HealthPet pet) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) =>
            PetHealthPage(store: widget.store, petId: pet.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sağlık Defteri')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editPet(context, widget.store),
        icon: const Icon(Icons.add),
        label: const Text('Hayvan ekle'),
      ),
      body: StreamBuilder<List<HealthPet>>(
        stream: _pets,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const _Message(
              icon: Icons.cloud_off,
              text: 'Sağlık defteri açılamadı. Bağlantınızı kontrol edin.',
            );
          }
          final pets = snapshot.data;
          if (pets == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (pets.isEmpty) {
            return const _Message(
              art: 'saglik',
              text: 'Hayvanınızı ekleyin. Aşı, parazit ilacı ve muayene '
                  'tarihlerini burada tutun. Bu bilgileri yalnızca siz '
                  'görürsünüz.',
            );
          }
          final now = DateTime.now();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              for (final pet in pets)
                Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: const CircleAvatar(child: Icon(Icons.pets)),
                    title: Text(pet.name),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text([
                          if (pet.species.isNotEmpty) pet.species,
                          ?pet.ageText(now),
                          if (pet.weights.isNotEmpty)
                            formatWeight(pet.weights.last.kg),
                        ].join(' · ')),
                        // Only what is close: a vaccine in ten months is not
                        // news on this screen.
                        for (final item
                            in pet.due(now).where((d) => d.daysLeft <= 30))
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: _DueChip(item: item),
                          ),
                      ],
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(pet),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Records, reminders and weight of one pet.
class PetHealthPage extends StatefulWidget {
  const PetHealthPage({super.key, required this.store, required this.petId});

  final PetHealthStore store;
  final String petId;

  @override
  State<PetHealthPage> createState() => _PetHealthPageState();
}

class _PetHealthPageState extends State<PetHealthPage> {
  late final Stream<HealthPet?> _pet = widget.store.watchPet(widget.petId);

  Future<void> _deletePet(HealthPet pet) async {
    final ok = await _confirm(
      context,
      '${pet.name} silinsin mi?',
      'Bütün sağlık kayıtları ve kiloları da silinir. Bu geri alınamaz.',
    );
    if (!ok || !mounted) return;
    _save(context, widget.store.deletePet(pet.id));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<HealthPet?>(
      stream: _pet,
      builder: (context, snapshot) {
        final pet = snapshot.data;
        if (pet == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Sağlık Defteri')),
            body: snapshot.connectionState == ConnectionState.waiting
                ? const Center(child: CircularProgressIndicator())
                : const _Message(
                    icon: Icons.pets,
                    text: 'Bu hayvanın kaydı açılamadı.',
                  ),
          );
        }
        final now = DateTime.now();
        final due = pet.due(now);
        final text = Theme.of(context).textTheme;
        return Scaffold(
          appBar: AppBar(
            title: Text(pet.name),
            actions: [
              IconButton(
                tooltip: 'Düzenle',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _editPet(context, widget.store, pet: pet),
              ),
              IconButton(
                tooltip: 'Sil',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _deletePet(pet),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (due.isNotEmpty) ...[
                Text('Sıradaki işler', style: text.titleMedium),
                const SizedBox(height: 8),
                for (final item in due)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _DueChip(item: item, showDate: true),
                  ),
                const SizedBox(height: 16),
              ],
              _SectionTitle(
                title: 'Kilo',
                action: 'Kilo ekle',
                onAdd: () => _addWeight(context, widget.store, pet),
              ),
              _WeightSection(store: widget.store, pet: pet),
              const SizedBox(height: 16),
              _SectionTitle(
                title: 'Kayıtlar',
                action: 'Kayıt ekle',
                onAdd: () => _addRecord(context, widget.store, pet),
              ),
              if (pet.records.isEmpty)
                const Text('Henüz kayıt yok.')
              else
                for (final record in pet.records)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(record.label),
                    subtitle: Text([
                      if (record.title.isNotEmpty) record.type.label,
                      _formatDay(record.date),
                      if (record.note.isNotEmpty) record.note,
                    ].join('\n')),
                    trailing: IconButton(
                      tooltip: 'Kaydı sil',
                      icon: const Icon(Icons.close),
                      onPressed: () async {
                        final ok = await _confirm(
                          context,
                          'Kayıt silinsin mi?',
                          '${record.label}, ${_formatDay(record.date)}',
                        );
                        if (ok && context.mounted) {
                          _save(
                            context,
                            widget.store.removeRecord(pet.id, record),
                          );
                        }
                      },
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _WeightSection extends StatelessWidget {
  const _WeightSection({required this.store, required this.pet});

  final PetHealthStore store;
  final HealthPet pet;

  @override
  Widget build(BuildContext context) {
    final weights = pet.weights;
    if (weights.isEmpty) return const Text('Henüz kilo girilmedi.');
    final last = weights.last;
    final change =
        weights.length < 2 ? 0.0 : last.kg - weights[weights.length - 2].kg;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          change.abs() < 0.005
              ? formatWeight(last.kg)
              : '${formatWeight(last.kg)} (son ölçümden '
                  '${formatWeight(change.abs())} '
                  '${change > 0 ? 'fazla' : 'az'})',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (weights.length > 1) ...[
          const SizedBox(height: 8),
          WeightChart(weights: weights),
        ],
        // The latest few are enough to correct a typo.
        for (final entry in weights.reversed.take(5))
          Row(
            children: [
              Expanded(child: Text(_formatDay(entry.date))),
              Text(formatWeight(entry.kg)),
              IconButton(
                tooltip: 'Kiloyu sil',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () =>
                    _save(context, store.removeWeight(pet.id, entry)),
              ),
            ],
          ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.action,
    required this.onAdd,
  });

  final String title;
  final String action;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          TextButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: Text(action),
          ),
        ],
      );
}

class _DueChip extends StatelessWidget {
  const _DueChip({required this.item, this.showDate = false});

  final DueItem item;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, ink) = item.isOverdue
        ? (scheme.errorContainer, scheme.onErrorContainer)
        : (scheme.secondaryContainer, scheme.onSecondaryContainer);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            item.isOverdue ? Icons.warning_amber : Icons.event,
            size: 18,
            color: ink,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${item.record.label}: ${item.whenText}'
              '${showDate ? ' (${_formatDay(item.record.nextDate!)})' : ''}',
              style: TextStyle(color: ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({this.icon = Icons.pets, this.art, required this.text});

  final IconData icon;
  final String? art;
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (art case final name?)
                Art3D(name, size: 150)
              else
                Icon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 16),
              Text(text, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
}

// --- forms ----------------------------------------------------------------

/// A bottom sheet form that stays above the keyboard.
Future<void> _showForm(BuildContext context, Widget child) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: child,
      ),
    );

Future<void> _editPet(
  BuildContext context,
  PetHealthStore store, {
  HealthPet? pet,
}) =>
    _showForm(context, _PetForm(store: store, pet: pet));

Future<void> _addRecord(
  BuildContext context,
  PetHealthStore store,
  HealthPet pet,
) =>
    _showForm(context, _RecordForm(store: store, pet: pet));

Future<void> _addWeight(
  BuildContext context,
  PetHealthStore store,
  HealthPet pet,
) =>
    _showForm(context, _WeightForm(store: store, pet: pet));

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.first,
    required this.last,
    required this.onChanged,
    this.clearable = false,
  });

  final String label;
  final DateTime? value;
  final DateTime first;
  final DateTime last;
  final ValueChanged<DateTime?> onChanged;
  final bool clearable;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final today = DateTime.now();
          var initial = value ?? today;
          if (initial.isBefore(first)) initial = first;
          if (initial.isAfter(last)) initial = last;
          final picked = await showDatePicker(
            context: context,
            initialDate: initial,
            firstDate: first,
            lastDate: last,
          );
          if (picked != null) onChanged(picked);
        },
        child: InputDecorator(
          isEmpty: value == null,
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: clearable && value != null
                ? IconButton(
                    tooltip: 'Tarihi kaldır',
                    icon: const Icon(Icons.close),
                    onPressed: () => onChanged(null),
                  )
                : const Icon(Icons.calendar_today_outlined),
          ),
          child: value == null ? null : Text(_formatDay(value!)),
        ),
      );
}

class _PetForm extends StatefulWidget {
  const _PetForm({required this.store, this.pet});

  final PetHealthStore store;
  final HealthPet? pet;

  @override
  State<_PetForm> createState() => _PetFormState();
}

class _PetFormState extends State<_PetForm> {
  late final _name = TextEditingController(text: widget.pet?.name);
  late String? _species = kFeedSpeciesOptions.contains(widget.pet?.species)
      ? widget.pet!.species
      : null;
  late DateTime? _birthDate = widget.pet?.birthDate;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'İsim yazın.');
      return;
    }
    _save(
      context,
      widget.store.savePet(
        petId: widget.pet?.id,
        name: name,
        species: _species ?? '',
        birthDate: _birthDate,
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            maxLength: 60,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: 'İsim', errorText: _error),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _species,
            decoration: const InputDecoration(labelText: 'Tür'),
            items: [
              for (final species in kFeedSpeciesOptions)
                DropdownMenuItem(value: species, child: Text(species)),
            ],
            onChanged: (value) => setState(() => _species = value),
          ),
          const SizedBox(height: 16),
          _DateField(
            label: 'Doğum tarihi (isteğe bağlı)',
            value: _birthDate,
            first: DateTime(1970),
            last: DateTime.now(),
            clearable: true,
            onChanged: (value) => setState(() => _birthDate = value),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _submit, child: const Text('Kaydet')),
        ],
      );
}

class _RecordForm extends StatefulWidget {
  const _RecordForm({required this.store, required this.pet});

  final PetHealthStore store;
  final HealthPet pet;

  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  final _title = TextEditingController();
  final _note = TextEditingController();
  HealthRecordType _type = HealthRecordType.vaccine;
  DateTime _date = DateTime.now();
  DateTime? _nextDate;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    _save(
      context,
      widget.store.addRecord(
        widget.pet.id,
        HealthRecord(
          id: widget.store.newId(),
          type: _type,
          title: _title.text.trim(),
          date: _date,
          nextDate: _nextDate,
          note: _note.text.trim(),
        ),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<HealthRecordType>(
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Kayıt türü'),
            items: [
              for (final type in HealthRecordType.values)
                DropdownMenuItem(value: type, child: Text(type.label)),
            ],
            onChanged: (value) => setState(() => _type = value ?? _type),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Adı (örneğin karma aşı)',
            ),
          ),
          const SizedBox(height: 8),
          _DateField(
            label: 'Yapıldığı tarih',
            value: _date,
            first: DateTime(1990),
            last: DateTime.now(),
            onChanged: (value) => setState(() {
              _date = value ?? _date;
              if (_nextDate != null && !_nextDate!.isAfter(_date)) {
                _nextDate = null;
              }
            }),
          ),
          const SizedBox(height: 16),
          _DateField(
            label: 'Sonraki tarih (isteğe bağlı)',
            value: _nextDate,
            first: DateTime(_date.year, _date.month, _date.day + 1),
            last: DateTime(_date.year + 10, _date.month, _date.day),
            clearable: true,
            onChanged: (value) => setState(() => _nextDate = value),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLength: 300,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Not'),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _submit, child: const Text('Kaydet')),
        ],
      );
}

class _WeightForm extends StatefulWidget {
  const _WeightForm({required this.store, required this.pet});

  final PetHealthStore store;
  final HealthPet pet;

  @override
  State<_WeightForm> createState() => _WeightFormState();
}

class _WeightFormState extends State<_WeightForm> {
  final _kg = TextEditingController();
  DateTime _date = DateTime.now();
  String? _error;

  @override
  void dispose() {
    _kg.dispose();
    super.dispose();
  }

  void _submit() {
    final kg = parseWeight(_kg.text);
    if (kg == null) {
      setState(() => _error = 'Kiloyu sayı olarak yazın, örneğin 4,2.');
      return;
    }
    _save(
      context,
      widget.store.addWeight(
        widget.pet.id,
        WeightEntry(id: widget.store.newId(), date: _date, kg: kg),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _kg,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Kilo (kg)',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 16),
          _DateField(
            label: 'Tarih',
            value: _date,
            first: DateTime(1990),
            last: DateTime.now(),
            onChanged: (value) => setState(() => _date = value ?? _date),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _submit, child: const Text('Kaydet')),
        ],
      );
}
