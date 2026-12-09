import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/clubs_api.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';

class EventRegisterScreen extends StatelessWidget {
  const EventRegisterScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('register_title'),
    body: AsyncView(
      skeleton: true,
      load: () => context.read<Session>().repo.tournament(id),
      builder: (context, tournament, _) {
        if (!tournament.registrationOpen) {
          return MessageView(
            icon: Icons.event_busy_outlined,
            text: context.t('reg_closed'),
          );
        }
        final category = tournament.category;
        if (!categorySizes.containsKey(category)) {
          return MessageView(
            icon: Icons.inbox_outlined,
            text: context.t('entry_no_category'),
          );
        }
        return RegistrationForm(
          id: id,
          category: category!,
          tournamentTitle: tournament.title,
          entryFee: tournament.entryFee,
        );
      },
    ),
  );
}

String entryError(BuildContext context, EntryResponse response) => context.tr(
  switch (response.code) {
    'category_rule' => 'entry_${response.rule}',
    'error_generic' || 'error_network' => response.code!,
    _ => 'entry_${response.code}',
  },
  {'n': (response.index ?? 0) + 1, 'team_size': response.teamSize ?? 0},
);

class RegistrationForm extends StatefulWidget {
  const RegistrationForm({
    super.key,
    required this.id,
    required this.category,
    this.tournamentTitle,
    this.entryFee,
  });
  final String id, category;
  final String? tournamentTitle;
  final double? entryFee;

  @override
  State<RegistrationForm> createState() => _RegistrationFormState();
}

class _PlayerFields {
  final name = TextEditingController();
  final id = TextEditingController();
  final otherCountry = TextEditingController();
  final year = TextEditingController();
  bool other = false;
  String? country, gender;

  void dispose() {
    for (final controller in [name, id, otherCountry, year]) {
      controller.dispose();
    }
  }
}

class _RegistrationFormState extends State<RegistrationForm> {
  final _team = TextEditingController();
  final _phone = TextEditingController();
  late final _players = List.generate(
    categorySizes[widget.category]!,
    (_) => _PlayerFields(),
  );
  EntryResponse? _response;
  bool _busy = false;

  @override
  void dispose() {
    _team.dispose();
    _phone.dispose();
    for (final player in _players) {
      player.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final team = _team.text.trim();
    final phone = _phone.text.trim();
    final players = <EntryPlayer>[];
    EntryResponse? error;
    if (team.isEmpty) {
      error = const EntryResponse(code: 'team_name_required');
    } else if (phone.replaceAll(RegExp(r'\D'), '').length < 8) {
      error = const EntryResponse(code: 'phone_required');
    }
    for (var i = 0; i < _players.length && error == null; i++) {
      final fields = _players[i];
      final name = fields.name.text.trim();
      final id = fields.id.text.trim();
      final country = fields.country == 'Other'
          ? fields.otherCountry.text.trim()
          : fields.country;
      final year = int.tryParse(fields.year.text.trim());
      final code = switch (fields.other) {
        _ when name.isEmpty => 'name_required',
        false
            when !RegExp(r'^\d{12}$')
                .hasMatch(id.replaceAll(RegExp(r'[-\s]'), '')) =>
          'bad_id',
        true when id.isEmpty => 'bad_id',
        true when country == null || country.isEmpty => 'country_required',
        true when year == null => 'bad_birth_year',
        true when fields.gender == null => 'bad_gender',
        _ => null,
      };
      if (code != null) {
        error = EntryResponse(code: code, index: i);
      } else {
        players.add(
          EntryPlayer(
            name,
            fields.other ? 'other' : 'mykad',
            id,
            country: country,
            gender: fields.gender,
            birthYear: year,
          ),
        );
      }
    }
    if (error != null) {
      setState(() => _response = error);
      return;
    }
    setState(() {
      _busy = true;
      _response = null;
    });
    try {
      final response = await context.read<Session>().repo.registerEntry(
        widget.id,
        team,
        phone,
        players,
      );
      if (!mounted) return;
      if (response.ok) {
        context.pop(true);
      } else {
        setState(() => _response = response);
      }
    } on AppException catch (error) {
      if (mounted) setState(() => _response = EntryResponse(code: error.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String key, {
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DarkField(
      controller: controller,
      hint: context.t(key),
      icon: Icons.edit_outlined,
      height: 54,
      keyboardType: keyboard ?? TextInputType.text,
    ),
  );

  Widget _dropdown(
    String label,
    String? value,
    Map<String, String> options,
    ValueChanged<String?> select,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: filledFieldDecoration(label: context.t(label)),
      items: [
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(context.t(option.value)),
          ),
      ],
      onChanged: select,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final category = widget.category;
    final response = _response;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (widget.tournamentTitle case final title?) ...[
          Text(title, style: roboto(size: 22, weight: FontWeight.w800)),
          const SizedBox(height: 16),
        ],
        if (formatFee(widget.entryFee, lang: context.lang) case final fee?) ...[
          SurfaceCard(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(child: Text(context.t('entry_fee'))),
                  Text(fee, style: roboto(size: 15, weight: FontWeight.w700)),
                ],
              ),
            ),
          ),
          if (widget.entryFee! > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                context.t('entry_fee_payment'),
                style: roboto(size: 13, color: C.grey),
              ),
            ),
          const SizedBox(height: 16),
        ],
        TextFormField(
          initialValue: context.t('category_$category'),
          readOnly: true,
          decoration: filledFieldDecoration(label: context.t('category'))
              .copyWith(floatingLabelBehavior: FloatingLabelBehavior.always),
        ),
        const SizedBox(height: 8),
        Text(context.t('rule_$category')),
        if (category.contains('veteran')) Text(context.t('age_rule')),
        const SizedBox(height: 16),
        _field(_team, 'team_name'),
        _field(_phone, 'entry_phone', keyboard: TextInputType.phone),
        for (final (index, player) in _players.indexed)
          Container(
            key: ValueKey('player-$index'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: response?.index == index ? C.red : C.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t('entry_player', {'n': index + 1})),
                const SizedBox(height: 8),
                PillTabs(
                  labels: [context.t('entry_mykad'), context.t('entry_other')],
                  index: player.other ? 1 : 0,
                  onChanged: (i) => setState(() {
                    player.other = i == 1;
                    player.id.clear();
                    _response = null;
                  }),
                ),
                const SizedBox(height: 12),
                _field(player.name, 'f_full_name'),
                _field(player.id, 'entry_id'),
                if (player.other) ...[
                  _dropdown('country', player.country, const {
                    'Brunei': 'brunei',
                    'Thailand': 'thailand',
                    'Indonesia': 'indonesia',
                    'Other': 'other_country',
                  }, (v) => setState(() => player.country = v)),
                  if (player.country == 'Other')
                    _field(player.otherCountry, 'country'),
                  _dropdown('f_gender', player.gender, const {
                    'L': 'entry_male',
                    'W': 'entry_female',
                  }, (v) => setState(() => player.gender = v)),
                  _field(
                    player.year,
                    'birth_year',
                    keyboard: TextInputType.number,
                  ),
                ],
                if (response?.index == index)
                  Text(
                    entryError(context, response!),
                    style: const TextStyle(color: C.red),
                  ),
              ],
            ),
          ),
        if (response != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              entryError(context, response),
              style: const TextStyle(color: C.red),
            ),
          ),
        Text(context.t('entry_id_consent'), style: roboto(color: C.grey)),
        const SizedBox(height: 6),
        Text(context.t('entry_id_retention'), style: roboto(color: C.grey)),
        const SizedBox(height: 12),
        RedButton(
          label: context.t('register_team'),
          loading: _busy,
          onPressed: _busy ? null : _submit,
          height: 54,
        ),
      ],
    );
  }
}
