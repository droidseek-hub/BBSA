import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/clubs_api.dart';
import '../data/complaints.dart';
import '../data/photo_encoding.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/photo_viewer.dart';

part 'complaint_form.dart';
part 'officer_complaints.dart';

class ComplaintsScreen extends StatelessWidget {
  const ComplaintsScreen({super.key, this.id});
  final String? id;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    if (session.accessPending) {
      return InnerScaffold(
        title: context.t('tile_aduan'),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (session.allows('complaints.manage')) {
      return _OfficerComplaints(key: ValueKey(id), id: id, repo: session.repo);
    }
    if (session.isClub && id != null) {
      final repo = session.repo;
      return InnerScaffold(
        title: context.t('tile_aduan'),
        showBrandStreak: true,
        body: AsyncView<Complaint>(
          key: ValueKey(id),
          load: () async {
            final items = await repo.myClubComplaints();
            return items.where((item) => item.id == id).firstOrNull ??
                (throw const AppException('complaint_not_found'));
          },
          builder: (context, item, _) => _complaintList(context, [
            _ComplaintReadout(repo: repo, item: item, private: true),
          ]),
        ),
      );
    }
    return _SenderComplaints(
      key: ValueKey(session.isClub),
      repo: session.repo,
      isClub: session.isClub,
    );
  }
}

Future<T?> _open<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

String _errorKey(Object error) =>
    error is AppException ? error.code : 'error_generic';

String _statusKey(ComplaintStatus status) => 'complaint_${status.name}';

String _dateTime(BuildContext context, DateTime date) {
  final local = date.toUtc().add(const Duration(hours: 8));
  final time =
      '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  return '${fmtDateShort(context.lang, local)}, $time';
}

Color _statusColor(BuildContext context, ComplaintStatus status) =>
    switch (status) {
      ComplaintStatus.baru =>
        context.isLight ? Colors.red.shade800 : Colors.red.shade300,
      ComplaintStatus.siasatan =>
        context.isLight ? Colors.amber.shade900 : Colors.amber.shade300,
      ComplaintStatus.menunggu =>
        context.isLight ? Colors.deepOrange.shade900 : Colors.orange.shade300,
      ComplaintStatus.selesai =>
        context.isLight ? Colors.green.shade800 : Colors.green.shade300,
    };

ListView _complaintList(BuildContext context, List<Widget> children) =>
    ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      physics: alwaysScrollablePhysics(context),
      children: children,
    );

class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.status);
  final ComplaintStatus status;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(context, status);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          '●  ${context.t(_statusKey(status))}',
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

typedef _SavedTicket = ({String ticket, String title, String sentAt});
const _ticketsKey = 'my_complaints';

Future<List<_SavedTicket>> _savedTickets(SharedPreferences prefs) async {
  await prefs.reload();
  final value = prefs.getString(_ticketsKey);
  if (value == null) return [];
  try {
    return [
      for (final row in jsonDecode(value) as List)
        (
          ticket: row['ticket'] as String,
          title: row['title'] as String,
          sentAt: row['sent_at'] as String,
        ),
    ];
  } on FormatException {
    return [];
  } on TypeError {
    return [];
  }
}

Future<void> _writeTickets(
  SharedPreferences prefs,
  List<_SavedTicket> tickets,
) async {
  final saved = await prefs.setString(
    _ticketsKey,
    jsonEncode([
      for (final item in tickets)
        {'ticket': item.ticket, 'title': item.title, 'sent_at': item.sentAt},
    ]),
  );
  if (!saved) throw const AppException('complaint_local_failed');
}

class _SenderComplaints extends StatefulWidget {
  const _SenderComplaints({
    super.key,
    required this.repo,
    required this.isClub,
  });
  final Repository repo;
  final bool isClub;

  @override
  State<_SenderComplaints> createState() => _SenderComplaintsState();
}

class _SenderComplaintsState extends State<_SenderComplaints> {
  Future<void>? _loading;
  List<Complaint> _clubComplaints = [];
  List<_SavedTicket> _tickets = [];
  bool _removing = false;

  Future<void> _load() async {
    if (widget.isClub) {
      final items = await widget.repo.myClubComplaints();
      if (!mounted) return;
      _clubComplaints = items;
    } else {
      _tickets = await _savedTickets(await SharedPreferences.getInstance());
    }
  }

  Future<void> _remove(String ticket) async {
    if (_removing) return;
    setState(() => _removing = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final tickets = await _savedTickets(prefs);
      tickets.removeWhere((item) => item.ticket == ticket);
      await _writeTickets(prefs, tickets);
      if (mounted) setState(() => _tickets = tickets);
    } catch (error) {
      if (mounted) showSnack(context, context.tr(_errorKey(error)));
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  void _refresh() => setState(() {
    _loading = _load();
  });

  @override
  Widget build(BuildContext context) {
    _loading ??= _load();
    return InnerScaffold(
      title: context.t('tile_aduan'),
      showBrandStreak: true,
      body: _complaintList(context, [
        FilledButton(
          onPressed: _removing
              ? null
              : () async {
                  await _open<void>(
                    context,
                    _ComplaintForm(repo: widget.repo, isClub: widget.isClub),
                  );
                  if (mounted) _refresh();
                },
          child: Text(context.t('complaint_new')),
        ),
        OutlinedButton(
          onPressed: () =>
              _open<void>(context, _TicketCheck(repo: widget.repo)),
          child: Text(context.t('complaint_check')),
        ),
        const SizedBox(height: 16),
        _SectionTitle('complaint_mine'),
        FutureBuilder<void>(
          future: _loading,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Column(
                children: [
                  Text(context.t(_errorKey(snapshot.error!))),
                  TextButton(
                    onPressed: _refresh,
                    child: Text(context.t('retry')),
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_clubComplaints.isEmpty && _tickets.isEmpty)
                  Text(context.t('empty')),
                for (final item in _clubComplaints)
                  ListTile(
                    title: Text(item.title),
                    subtitle: Text(
                      '${item.ticket} · ${context.t(_statusKey(item.status))}',
                    ),
                    onTap: () => _open<void>(
                      context,
                      _ComplaintDetail(repo: widget.repo, item: item),
                    ),
                  ),
                for (final item in _tickets)
                  ListTile(
                    title: Text(item.title),
                    subtitle: Text(item.ticket),
                    onTap: () => _open<void>(
                      context,
                      _TicketCheck(repo: widget.repo, ticket: item.ticket),
                    ),
                    trailing: IconButton(
                      tooltip: context.t('complaint_remove_local'),
                      onPressed: _removing ? null : () => _remove(item.ticket),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
              ],
            );
          },
        ),
      ]),
    );
  }
}

class _TicketCheck extends StatefulWidget {
  const _TicketCheck({required this.repo, this.ticket});
  final Repository repo;
  final String? ticket;

  @override
  State<_TicketCheck> createState() => _TicketCheckState();
}

class _TicketCheckState extends State<_TicketCheck> {
  late final _ticket = TextEditingController(text: widget.ticket);
  String? _checkedTicket;
  int _lookup = 0;

  @override
  void initState() {
    super.initState();
    _checkedTicket = widget.ticket;
  }

  @override
  void dispose() {
    _ticket.dispose();
    super.dispose();
  }

  void _check() {
    setState(() {
      _checkedTicket = _ticket.text.trim();
      _lookup++;
    });
  }

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('complaint_check'),
    showBrandStreak: true,
    body: _complaintList(context, [
      TextField(
        controller: _ticket,
        decoration: InputDecoration(labelText: context.t('complaint_ticket')),
        onSubmitted: (_) => _check(),
        textCapitalization: TextCapitalization.characters,
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _check,
        child: Text(context.t('complaint_check')),
      ),
      if (_checkedTicket case final ticket?)
        ticket.isEmpty
            ? Text(context.t('complaint_ticket_not_found'))
            : _TicketResult(
                key: ValueKey(_lookup),
                repo: widget.repo,
                ticket: ticket,
              ),
    ]),
  );
}

class _TicketResult extends StatefulWidget {
  const _TicketResult({super.key, required this.repo, required this.ticket});
  final Repository repo;
  final String ticket;

  @override
  State<_TicketResult> createState() => _TicketResultState();
}

class _TicketResultState extends State<_TicketResult> {
  late final _result = widget.repo.complaintStatus(widget.ticket);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _result,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) return Text(context.t(_errorKey(snapshot.error!)));
      return _ComplaintReadout(
        repo: widget.repo,
        item: snapshot.data!,
        private: false,
      );
    },
  );
}

class _ComplaintDetail extends StatelessWidget {
  const _ComplaintDetail({required this.repo, required this.item});
  final Repository repo;
  final Complaint item;

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('tile_aduan'),
    showBrandStreak: true,
    body: _complaintList(context, [
      _ComplaintReadout(repo: repo, item: item, private: true),
    ]),
  );
}

class _ComplaintReadout extends StatelessWidget {
  const _ComplaintReadout({
    required this.repo,
    required this.item,
    required this.private,
  });
  final Repository repo;
  final Complaint item;
  final bool private;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(item.ticket),
      _StatusBadge(item.status),
      const SizedBox(height: 12),
      Text(item.title, style: Theme.of(context).textTheme.titleLarge),
      if (private && item.body != null) Text(item.body!),
      if (private && item.files.isNotEmpty)
        _Attachments(repo: repo, files: item.files),
      if (item.replies.isNotEmpty) ...[
        const SizedBox(height: 12),
        _SectionTitle('complaint_reply'),
        for (final reply in item.replies) _ReplyText(reply: reply),
      ],
    ],
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Text(
      context.t(label),
      style: const TextStyle(fontWeight: FontWeight.bold),
    ),
  );
}

class _ReplyText extends StatelessWidget {
  const _ReplyText({required this.reply, this.onLongPress});
  final ComplaintReply reply;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => InkWell(
    onLongPress: onLongPress,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(reply.body),
          Text(
            _dateTime(context, reply.createdAt),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}

class _Attachments extends StatelessWidget {
  const _Attachments({required this.repo, required this.files});
  final Repository repo;
  final List<ComplaintFile> files;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SectionTitle('complaint_evidence'),
      for (final file in files)
        _Attachment(key: ValueKey(file.path), repo: repo, file: file),
    ],
  );
}

class _Attachment extends StatefulWidget {
  const _Attachment({super.key, required this.repo, required this.file});
  final Repository repo;
  final ComplaintFile file;

  @override
  State<_Attachment> createState() => _AttachmentState();
}

class _AttachmentState extends State<_Attachment> {
  late final Future<String> _thumbnail = widget.repo.complaintFileUrl(
    widget.file.path,
  );
  bool _opening = false;

  Future<void> _view() async {
    setState(() => _opening = true);
    try {
      final url = await widget.repo.complaintFileUrl(widget.file.path);
      if (!mounted) return;
      if (widget.file.isPdf) {
        if (!await launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        )) {
          throw const AppException('error_generic');
        }
      } else {
        await showFullScreenPhoto(context, url);
      }
    } catch (error) {
      if (mounted) showSnack(context, context.tr(_errorKey(error)));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final bytes = file.size;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: file.isPdf
              ? const Icon(Icons.picture_as_pdf)
              : SizedBox.square(
                  dimension: 46,
                  child: FutureBuilder(
                    future: _thumbnail,
                    builder: (context, snapshot) => snapshot.hasData
                        ? BbsaImage(snapshot.data, fit: BoxFit.cover)
                        : const Icon(Icons.image_outlined),
                  ),
                ),
          title: Text(file.name),
          subtitle: bytes == null
              ? null
              : Text(
                  bytes >= 1024 * 1024
                      ? context.t('complaint_size_mb', {
                          'size': (bytes / (1024 * 1024)).toStringAsFixed(1),
                        })
                      : context.t('complaint_size_kb', {
                          'size': (bytes / 1024).toStringAsFixed(1),
                        }),
                ),
        ),
        OutlinedButton.icon(
          onPressed: _opening ? null : _view,
          icon: const Icon(Icons.visibility_outlined),
          label: Text(context.t('complaint_view_file')),
        ),
      ],
    );
  }
}
