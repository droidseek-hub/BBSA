import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/clubs_api.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';

class ClubCard extends StatelessWidget {
  const ClubCard({super.key, required this.club, this.qr = false});
  final Club club;
  final bool qr;

  @override
  Widget build(BuildContext context) {
    final color = switch (club.state) {
      'aktif' => const Color(0xFF17652F),
      'tidak_aktif' => const Color(0xFF595959),
      _ => const Color(0xFFB51D26),
    };
    return Card(
      margin: EdgeInsets.zero,
      color: C.panel,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (qr)
              const Center(
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: BbsaImage('asset:logo'),
                ),
              ),
            Text(
              club.name,
              style: roboto(size: 22, weight: FontWeight.w700, color: C.ink),
            ),
            Text(club.number, style: roboto(size: 17, color: C.ink)),
            const SizedBox(height: 12),
            for (final contact in [
              [club.contact1, club.phone1],
              [club.contact2, club.phone2],
            ])
              if (contact.nonNulls.isNotEmpty)
                Text(
                  contact.nonNulls.join(' · '),
                  style: roboto(size: 15, color: C.ink),
                ),
            Align(
              alignment: Alignment.centerLeft,
              child: Chip(
                backgroundColor: color,
                label: Text(
                  context.t('club_${club.state}'),
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
            Text(
              "${context.t('sah_sehingga')} ${club.expiresOn == null ? '—' : fmtDate(context.lang, club.expiresOn!)}",
              style: const TextStyle(color: C.ink),
            ),
            if (club.state == 'ditamatkan' && club.reason != null)
              Text(club.reason!, style: const TextStyle(color: C.ink)),
            if (qr) ...[
              const SizedBox(height: 12),
              Center(
                child: QrImageView(
                  data: club.number,
                  size: 150,
                  backgroundColor: Colors.white,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ClubsScreen extends StatefulWidget {
  const ClubsScreen({super.key});

  @override
  State<ClubsScreen> createState() => _ClubsScreenState();
}

class _ClubsScreenState extends State<ClubsScreen> {
  final _search = TextEditingController();
  String _query = '';
  int _version = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    return InnerScaffold(
      title: context.t('clubs'),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (session.allows('members.create')) ...[
              RedButton(
                label: context.t('create_club'),
                onPressed: () async {
                  if (await context.push<bool>('/admin/kelab/baru') == true &&
                      mounted) {
                    setState(() => _version++);
                  }
                },
              ),
              const SizedBox(height: 12),
            ],
            DarkField(
              controller: _search,
              hint: context.t('club_search'),
              icon: Icons.search,
              onChanged: (query) => setState(() => _query = query.trim()),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: AsyncView<List<Club>>(
                key: ValueKey((_query, _version)),
                load: () => session.repo.listClubs(_query),
                isEmpty: (clubs) => clubs.isEmpty,
                builder: (context, clubs, reload) => ListView(
                  children: [
                    for (final club in clubs)
                      Card(
                        child: ListTile(
                          title: Text(club.name),
                          subtitle: Text(
                            '${club.number} · ${context.t('club_${club.state}')}',
                          ),
                          onTap: () async {
                            if (await showDialog<bool>(
                                      context: context,
                                      builder: (_) => _ClubDetail(club: club),
                                    ) ==
                                    true &&
                                context.mounted) {
                              reload();
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClubDetail extends StatefulWidget {
  const _ClubDetail({required this.club});
  final Club club;

  @override
  State<_ClubDetail> createState() => _ClubDetailState();
}

class _ClubDetailState extends State<_ClubDetail> {
  final _reason = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _update(bool reinstating) async {
    final repo = context.read<Session>().repo;
    final reason = _reason.text.trim();
    if (!reinstating && reason.isEmpty) {
      setState(() => _error = 'reason_required');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (reinstating) {
        await repo.reinstateClub(widget.club.number);
      } else {
        await repo.terminateClub(widget.club.number, reason);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reinstating = widget.club.state == 'ditamatkan';
    final editable = context.watch<Session>().allows('members.edit');
    return AlertDialog(
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClubCard(club: widget.club),
            if (editable && !reinstating) ...[
              const SizedBox(height: 12),
              DarkField(
                controller: _reason,
                hint: context.t('terminate_reason'),
                icon: Icons.edit_outlined,
              ),
            ],
            if (_error != null) Text(context.t(_error!)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(context.t('close')),
        ),
        if (editable)
          TextButton(
            onPressed: _busy ? null : () => _update(reinstating),
            child: Text(
              context.t(reinstating ? 'reinstate_club' : 'terminate_club'),
            ),
          ),
      ],
    );
  }
}

class CreateClubScreen extends StatefulWidget {
  const CreateClubScreen({super.key});

  @override
  State<CreateClubScreen> createState() => _CreateClubScreenState();
}

class _CreateClubScreenState extends State<CreateClubScreen> {
  static const _labels = {
    'name': 'club_name',
    'contact1_name': 'contact1_name',
    'contact1_phone': 'contact1_phone',
    'contact2_name': 'contact2_name',
    'contact2_phone': 'contact2_phone',
    'email': 'f_email',
    'password': 'temporary_password',
  };
  final _fields = {
    for (final key in _labels.keys) key: TextEditingController(),
  };
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final input = {
      for (final entry in _fields.entries)
        if (entry.value.text.trim().isNotEmpty)
          entry.key: entry.key == 'password'
              ? entry.value.text
              : entry.value.text.trim(),
    };
    if ([
      'name',
      'contact1_name',
      'contact1_phone',
      'email',
      'password',
    ].any((key) => !input.containsKey(key))) {
      setState(() => _error = 'required');
      return;
    }
    if (_busy) return;
    if (input['password']!.length < 8) {
      setState(() => _error = 'weak_password');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final number = await context.read<Session>().repo.createClub(input);
      if (!mounted) return;
      _fields['password']!.clear();
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text(context.t('create_club')),
          content: SelectableText(
            "${context.t('club_number')} · $number\n${context.t('temporary_password')} · ${input['password']}",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.t('done')),
            ),
          ],
        ),
      );
      if (mounted) context.pop(true);
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('create_club'),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final entry in _labels.entries) ...[
          DarkField(
            controller: _fields[entry.key]!,
            hint: context.t(entry.value),
            icon: Icons.edit_outlined,
            height: 54,
            obscure: entry.key == 'password',
            keyboardType: entry.key.endsWith('_phone')
                ? TextInputType.phone
                : entry.key == 'email'
                ? TextInputType.emailAddress
                : TextInputType.text,
          ),
          const SizedBox(height: 12),
        ],
        if (_error != null)
          Text(context.t(_error!), style: const TextStyle(color: C.red)),
        RedButton(
          label: context.t('create_club'),
          loading: _busy,
          onPressed: _busy ? null : _submit,
          height: 54,
        ),
      ],
    ),
  );
}
