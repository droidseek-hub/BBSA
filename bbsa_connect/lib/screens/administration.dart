import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'payment_form.dart';
import 'payment_info_editor.dart';

typedef _Save = Future<String?> Function(Map<String, String> values);

class _Input {
  const _Input(
    this.key,
    this.label, {
    this.value = '',
    this.options,
    this.keyboard,
  });
  final String key, label, value;
  final Map<String, String>? options;
  final TextInputType? keyboard;
}

Future<bool> _edit(
  BuildContext context,
  String title,
  List<_Input> inputs,
  _Save save, {
  String action = 'save',
}) async {
  final message = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _EditDialog(title, inputs, save, action),
  );
  if (!context.mounted || message == null) return false;
  showSnack(context, message);
  return true;
}

class _EditDialog extends StatefulWidget {
  const _EditDialog(this.title, this.inputs, this.save, this.action);
  final String title, action;
  final List<_Input> inputs;
  final _Save save;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _values = {
    for (final input in widget.inputs) input.key: input.value,
  };
  AppException? _error;
  bool _busy = false;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await widget.save(
        _values.map((key, value) => MapEntry(key, value.trim())),
      );
      if (mounted) Navigator.pop(context, message ?? context.tr('saved'));
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    String? fieldError(_Input input) =>
        error?.detail == input.key ? context.t(error!.code) : null;
    return AlertDialog(
      scrollable: true,
      title: Text(context.t(widget.title)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final input in widget.inputs)
            if (input.options case final options?)
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: input.value,
                decoration: InputDecoration(
                  labelText: context.t(input.label),
                  errorText: fieldError(input),
                ),
                items: [
                  for (final option in options.entries)
                    DropdownMenuItem(
                      value: option.key,
                      child: Text(context.t(option.value)),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (value) => _values[input.key] = value!,
              )
            else
              TextFormField(
                initialValue: input.value,
                enabled: !_busy,
                keyboardType: input.keyboard,
                decoration: InputDecoration(
                  labelText: context.t(input.label),
                  errorText: fieldError(input),
                ),
                onChanged: (value) => _values[input.key] = value,
              ),
          if (error != null &&
              !widget.inputs.any((input) => input.key == error.detail))
            Text(
              context.t(error.code),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(context.t('cancel')),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(context.t(widget.action)),
        ),
      ],
    );
  }
}

String _memberNo(Map<String, String> values) {
  final number = values['member_no']!.toUpperCase();
  if (number.isEmpty) throw const AppException('invalid_input', 'member_no');
  return number;
}

class MembersDirectoryScreen extends StatefulWidget {
  const MembersDirectoryScreen({super.key});

  @override
  State<MembersDirectoryScreen> createState() => _MembersDirectoryScreenState();
}

class _MembersDirectoryScreenState extends State<MembersDirectoryScreen> {
  String _query = '';
  int _version = 0;

  Future<void> _details(Member member, Session session) async {
    final edit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(member.fullName),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(member.memberNo),
            if (member.shortName case final name?) Text(name),
            Text(member.phoneDisplay),
            if (member.email case final email?) Text(email),
            Text(member.category),
            Text(context.t(member.gender == 'L' ? 'lelaki' : 'wanita')),
            Text(context.t(_statusKey(member))),
            if (member.expiresOn case final date?)
              Text(fmtDate(context.lang, date)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('close')),
          ),
          if (context.watch<Session>().allows('members.edit'))
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.t('edit')),
            ),
        ],
      ),
    );
    if (edit != true || !mounted) return;
    final saved = await _edit(
      context,
      'edit_member',
      [
        _Input('full_name', 'f_full_name', value: member.fullName),
        _Input('short_name', 'short_name', value: member.shortName ?? ''),
        _Input(
          'phone',
          'f_phone',
          value: member.phone,
          keyboard: TextInputType.phone,
        ),
        _Input(
          'gender',
          'f_gender',
          value: member.gender,
          options: const {'L': 'lelaki', 'W': 'wanita'},
        ),
        _Input('category', 'f_category', value: member.category),
      ],
      (values) async {
        final original = {
          'full_name': member.fullName,
          'short_name': member.shortName ?? '',
          'phone': member.phone,
          'gender': member.gender,
          'category': member.category,
        };
        final changes = Map.of(values)
          ..removeWhere((key, value) => original[key]?.trim() == value);
        if (changes.isEmpty) return null;
        await session.repo.updateMember(member.memberNo, changes);
        if (member.id == session.member?.id) await session.refresh();
        return null;
      },
    );
    if (saved && mounted) setState(() => _version++);
  }

  String _statusKey(Member member) => switch (member.status) {
    MemberStatus.aktif => 'aktif',
    MemberStatus.tamat => 'tamat',
    MemberStatus.tidakAktif => 'tidak_aktif',
  };

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    return InnerScaffold(
      title: context.t('members_directory'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                labelText: context.t('search_members'),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          if (session.allows('members.create'))
            TextButton(
              onPressed: () async {
                await context.push('/admin/ahli/baru');
                if (mounted) setState(() => _version++);
              },
              child: Text(context.t('new_member')),
            ),
          Expanded(
            child: AsyncView<List<Member>>(
              key: ValueKey(_version),
              load: session.repo.members,
              builder: (context, rows, _) {
                final matches = rows
                    .where(
                      (member) =>
                          '${member.memberNo} ${member.fullName} ${member.shortName ?? ''}'
                              .toLowerCase()
                              .contains(_query),
                    )
                    .toList();
                if (matches.isEmpty) {
                  return Center(child: Text(context.t('empty')));
                }
                return ListView.builder(
                  itemCount: matches.length,
                  itemBuilder: (context, index) {
                    final member = matches[index];
                    return ListTile(
                      title: Text(member.fullName),
                      subtitle: Text(
                        "${member.memberNo} · ${context.t(_statusKey(member))}",
                      ),
                      onTap: () => _details(member, session),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class PositionsScreen extends StatefulWidget {
  const PositionsScreen({super.key});

  @override
  State<PositionsScreen> createState() => _PositionsScreenState();
}

class _PositionsScreenState extends State<PositionsScreen> {
  int _version = 0;

  Future<void> _assign(
    Session session, {
    String no = '',
    String position = '',
  }) async {
    final saved = await _edit(
      context,
      'assign_position',
      [
        _Input('member_no', 'f_member_no', value: no),
        _Input(
          'position',
          'positions',
          value: position,
          options: const {'': 'remove_position', ...positionLabels},
        ),
      ],
      (values) async {
        final position = values['position']!;
        final replaced = await session.repo.assignPosition(
          _memberNo(values),
          position.isEmpty ? null : position,
        );
        if (!mounted) return null;
        final message = replaced == null
            ? null
            : context.tr('position_replaced', {'no': replaced});
        await session.refreshAccess();
        return message;
      },
    );
    if (saved && mounted) setState(() => _version++);
  }

  Future<void> _acting(Session session, String number, bool end) async {
    DateTime? until;
    if (!end) {
      final today = DateUtils.dateOnly(DateTime.now());
      until = await showDatePicker(
        context: context,
        initialDate: today,
        firstDate: today,
        lastDate: DateTime(today.year + 1, today.month, today.day),
      );
      if (until == null || !mounted) return;
    }
    final saved = await _edit(
      context,
      end ? 'end_acting' : 'set_acting',
      [_Input('member_no', 'f_member_no', value: number)],
      (values) async {
        await session.repo.setActing(_memberNo(values), until);
        await session.refreshAccess();
        return null;
      },
    );
    if (saved && mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    return InnerScaffold(
      title: context.t('positions'),
      body: Column(
        children: [
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => _assign(session, position: 'pengerusi'),
                child: Text(context.t('assign_position')),
              ),
              TextButton(
                onPressed: () => context.push('/admin/jawatan/peranan'),
                child: Text(context.t('roles')),
              ),
            ],
          ),
          Expanded(
            child: AsyncView<List<Map<String, dynamic>>>(
              key: ValueKey(_version),
              load: session.repo.positionHolders,
              isEmpty: (rows) => rows.isEmpty,
              builder: (context, rows, _) => ListView(
                children: [
                  for (final row in rows)
                    ListTile(
                      title: Text(row['name'] as String),
                      subtitle: Text(
                        "${row['member_no']} · ${context.t('position_${row['position']}')}",
                      ),
                      onTap: () => _assign(
                        session,
                        no: row['member_no'] as String,
                        position: row['position'] as String,
                      ),
                      trailing:
                          const {
                            'timbalan_pengerusi',
                            'penolong_setiausaha',
                            'penolong_bendahari',
                          }.contains(row['position'])
                          ? PopupMenuButton<bool>(
                              onSelected: (end) => _acting(
                                session,
                                row['member_no'] as String,
                                end,
                              ),
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: false,
                                  child: Text(context.t('set_acting')),
                                ),
                                PopupMenuItem(
                                  value: true,
                                  child: Text(context.t('end_acting')),
                                ),
                              ],
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TreasuryScreen extends StatefulWidget {
  const TreasuryScreen({super.key});

  @override
  State<TreasuryScreen> createState() => _TreasuryScreenState();
}

class _TreasuryScreenState extends State<TreasuryScreen> {
  int _tab = 0;
  int _version = 0;

  Future<void> _receipt(Repository repo, String path) async {
    try {
      final url = await repo.receiptUrl(path);
      if (!mounted) return;
      if (path.toLowerCase().endsWith('.pdf')) {
        if (!await launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        )) {
          throw const AppException('error_generic');
        }
      } else {
        await showDialog<void>(
          context: context,
          builder: (context) => Dialog(
            child: InteractiveViewer(
              child: Image.network(
                url,
                errorBuilder: (_, _, _) => Text(context.t('error_generic')),
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          context.tr(e is AppException ? e.code : 'error_generic'),
        );
      }
    }
  }

  Future<void> _record(Repository repo) async {
    final status = await showModalBottomSheet<PaymentStatus>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => PaymentForm(repo: repo, record: true),
    );
    if (status == null || !mounted) return;
    showSnack(
      context,
      context.tr(
        status == PaymentStatus.pending
            ? 'payment_waiting'
            : 'payment_recorded',
      ),
    );
    setState(() => _version++);
  }

  Future<void> _change(Repository repo, Payment payment, String action) async {
    final saved = await _edit(
      context,
      action,
      [
        _Input(
          'note',
          action == 'approve_payment' ? 'optional_note' : 'required_note',
        ),
      ],
      (values) async {
        final note = values['note']!;
        if (action != 'approve_payment' && note.isEmpty) {
          throw const AppException('note_required', 'note');
        }
        if (action == 'void_payment') {
          await repo.voidPayment(payment.id, note);
        } else {
          await repo.reviewPayment(
            payment.id,
            action == 'approve_payment',
            note.isEmpty ? null : note,
          );
        }
        return null;
      },
      action: action,
    );
    if (saved && mounted) setState(() => _version++);
  }

  Future<void> _fee(Repository repo) async {
    try {
      final fee = await repo.annualFee();
      if (!mounted) return;
      await _edit(
        context,
        'annual_fee',
        [
          _Input(
            'amount',
            'annual_fee',
            value: fee.toStringAsFixed(2),
            keyboard: const TextInputType.numberWithOptions(decimal: true),
          ),
        ],
        (values) async {
          final amount = double.tryParse(values['amount']!);
          if (amount == null || !amount.isFinite || amount <= 0) {
            throw const AppException('invalid_input', 'amount');
          }
          await repo.updateAnnualFee(amount);
          return null;
        },
      );
    } on AppException catch (e) {
      if (mounted) showSnack(context, context.tr(e.code));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final repo = session.repo;
    return InnerScaffold(
      title: context.t('treasury'),
      body: Column(
        children: [
          Wrap(
            spacing: 8,
            children: [
              if (session.allows('payments.record'))
                TextButton(
                  onPressed: () => _record(repo),
                  child: Text(context.t('record_payment')),
                ),
              if (session.allows('fees.settings'))
                TextButton(
                  onPressed: () => _fee(repo),
                  child: Text(context.t('annual_fee')),
                ),
              if (session.allows('fees.settings'))
                TextButton(
                  onPressed: () async {
                    final cleanedUp = await showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      isDismissible: false,
                      enableDrag: false,
                      builder: (_) => PaymentInfoEditor(
                        repo: repo,
                        canViewMembers: session.allows('members.view'),
                      ),
                    );
                    if (cleanedUp != null && context.mounted) {
                      showSnack(context, context.t(cleanedUp
                        ? 'payment_info_saved'
                        : 'payment_qr_cleanup_failed'));
                    }
                  },
                  child: Text(context.t('payment_info')),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: PillTabs(
              labels: [
                context.t('payment_pending'),
                context.t('payment_history'),
              ],
              index: _tab,
              onChanged: (tab) => setState(() => _tab = tab),
            ),
          ),
          Expanded(
            child: AsyncView<List<Payment>>(
              key: ValueKey((_tab, _version)),
              load: () => repo.paymentQueue(_tab == 0 ? 'pending' : null),
              isEmpty: (rows) => rows.isEmpty,
              builder: (context, rows, _) => ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final payment = rows[i];
                  return ExpansionTile(
                    title: Text(
                      "${payment.name ?? ''} · ${fmtMoney(payment.amount)}",
                    ),
                    subtitle: Text(
                      [
                        payment.memberNo ?? '',
                        fmtDate(context.lang, payment.date),
                        context.t('payment_${payment.status.name}'),
                        if (payment.method case final method?)
                          context.t('method_$method'),
                      ].join(' · '),
                    ),
                    children: [
                      if (payment.memberNote case final note?)
                        ListTile(
                          title: Text(context.t('member_note')),
                          subtitle: Text(note),
                        ),
                      if (payment.reviewNote case final note?)
                        ListTile(
                          title: Text(context.t('review_note')),
                          subtitle: Text(note),
                        ),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (payment.receiptPath case final path?)
                            TextButton(
                              onPressed: () => _receipt(repo, path),
                              child: Text(context.t('view_receipt')),
                            ),
                          if (payment.status == PaymentStatus.pending &&
                              session.allows('payments.confirm'))
                            for (final action in [
                              'approve_payment',
                              'reject_payment',
                            ])
                              TextButton(
                                onPressed: () => _change(repo, payment, action),
                                child: Text(context.t(action)),
                              ),
                          if (payment.status == PaymentStatus.success &&
                              session.allows('payments.void'))
                            TextButton(
                              onPressed: () =>
                                  _change(repo, payment, 'void_payment'),
                              child: Text(context.t('void_payment')),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PointsRulesScreen extends StatefulWidget {
  const PointsRulesScreen({super.key});

  @override
  State<PointsRulesScreen> createState() => _PointsRulesScreenState();
}

class _PointsRulesScreenState extends State<PointsRulesScreen> {
  int _version = 0;

  Future<void> _rule(
    Repository repo,
    Map<int, int> rules, {
    int? position,
  }) async {
    final saved = await _edit(
      context,
      position == null ? 'add_points_rule' : 'edit_points_rule',
      [
        if (position == null)
          const _Input(
            'position',
            'points_position',
            keyboard: TextInputType.number,
          ),
        _Input(
          'points',
          'mata',
          value: position == null ? '' : '${rules[position]}',
          keyboard: TextInputType.number,
        ),
      ],
      (values) async {
        final place = position ?? int.tryParse(values['position']!);
        final points = int.tryParse(values['points']!);
        if (place == null || place < 0 || place > 64) {
          throw const AppException('points_position', 'position');
        }
        if (position == null && rules.containsKey(place)) {
          throw const AppException('points_rule_exists', 'position');
        }
        if (points == null || points < 0 || points > 10000) {
          throw const AppException('points_range', 'points');
        }
        await repo.savePoints(place, points);
        return null;
      },
    );
    if (saved && mounted) setState(() => _version++);
  }

  Future<void> _delete(Repository repo, int position) async {
    final saved = await _edit(context, 'delete_points_rule', [], (_) async {
      await repo.deletePoints(position);
      return null;
    }, action: 'delete');
    if (saved && mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('ranking_points'),
      body: AsyncView<Map<int, int>>(
        key: ValueKey(_version),
        load: repo.pointsRules,
        builder: (context, rules, _) => ListView(
          children: [
            TextButton(
              onPressed: () => _rule(repo, rules),
              child: Text(context.t('add_points_rule')),
            ),
            for (final rule in rules.entries)
              ListTile(
                title: Text(
                  rule.key == 0
                      ? context.t('participation')
                      : context.t('placing', {'n': rule.key}),
                ),
                subtitle: Text('${rule.value} ${context.t('mata')}'),
                onTap: () => _rule(repo, rules, position: rule.key),
                trailing: IconButton(
                  tooltip: context.t('delete_points_rule'),
                  onPressed: () => _delete(repo, rule.key),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  String? _table;
  static const _tables = [
    'payments',
    'fee_settings',
    'points_rules',
    'ranking_adjustments',
    'acting_assignments',
    'members',
    'applications',
    'tournaments',
  ];

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    return InnerScaffold(
      title: context.t('audit_log'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: DropdownButtonFormField<String>(
              initialValue: _table ?? '',
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(context.t('audit_all')),
                ),
                for (final table in _tables)
                  DropdownMenuItem(
                    value: table,
                    child: Text(context.t('audit_$table')),
                  ),
              ],
              onChanged: (table) =>
                  setState(() => _table = table == '' ? null : table),
            ),
          ),
          Expanded(
            child: AsyncView<List<Map<String, dynamic>>>(
              key: ValueKey(_table),
              load: () => repo.auditEntries(_table),
              isEmpty: (rows) => rows.isEmpty,
              builder: (context, rows, _) => ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final actor = (row['actor_name'] as String?)?.trim();
                  final date = DateTime.parse(row['at'] as String).toLocal();
                  final time = MaterialLocalizations.of(context)
                      .formatTimeOfDay(TimeOfDay.fromDateTime(date));
                  return ListTile(
                    title: Text(
                      context.t('audit_${row['action']}', {
                        'actor': actor == null || actor.isEmpty
                            ? context.t('system_actor')
                            : actor,
                        'table': context.t('audit_${row['table_name']}'),
                      }),
                    ),
                    subtitle: Text('${fmtDate(context.lang, date)} · $time'),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
