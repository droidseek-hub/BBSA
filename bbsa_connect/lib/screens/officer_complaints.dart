part of 'complaints.dart';

class _OfficerComplaints extends StatefulWidget {
  const _OfficerComplaints({super.key, required this.repo, this.id});
  final Repository repo;
  final String? id;

  @override
  State<_OfficerComplaints> createState() => _OfficerComplaintsState();
}

class _OfficerComplaintsState extends State<_OfficerComplaints> {
  ComplaintStatus _filter = ComplaintStatus.baru;
  String? _expanded;
  bool _searching = false;
  String _query = '';

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('complaint_manage'),
    showBrandStreak: true,
    action: IconButton(
      tooltip: context.t('complaint_search'),
      icon: Icon(_searching ? Icons.close : Icons.search),
      onPressed: () => setState(() {
        _searching = !_searching;
        if (!_searching) _query = '';
      }),
    ),
    body: Column(
      children: [
        Text(
          context.t('complaint_records'),
          style: TextStyle(color: context.c.grey),
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(
                labelText: context.t('complaint_search'),
                hintText: context.t('complaint_search_hint'),
              ),
              onChanged: (value) => setState(() {
                _query = value.trim().toLowerCase();
                _expanded = null;
                _anchorId = null;
              }),
            ),
          ),
        Expanded(
          child: AsyncView<OfficerComplaints>(
            load: _load,
            builder: (context, data, reload) {
              final rows = data.complaints;
              final visible = rows
                  .where(
                    (row) => _query.isEmpty
                        ? row.status == _filter
                        : [row.ticket, row.sender, row.club, row.title].any(
                            (value) =>
                                value?.toLowerCase().contains(_query) ?? false,
                          ),
                  )
                  .toList();
              return Column(
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        for (final status in ComplaintStatus.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              selected: _query.isEmpty && _filter == status,
                              label: Text(
                                '${context.t(_statusKey(status))} (${rows.where((row) => row.status == status).length})',
                                style: TextStyle(
                                  color: _statusColor(context, status),
                                ),
                              ),
                              selectedColor: _statusColor(
                                context,
                                status,
                              ).withValues(alpha: .19),
                              onSelected: (_) => setState(() {
                                _searching = false;
                                _query = '';
                                _expanded = null;
                                _anchorId = null;
                                _filter = status;
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: reload,
                      child: _list(context, visible, data.memberId, reload),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );

  // Start at the linked complaint while keeping newer cards above it.
  static const _noticeAnchor = ValueKey('complaint-anchor');
  bool _noticeOpened = false;
  String? _anchorId;

  Widget _list(
    BuildContext context,
    List<Complaint> visible,
    String? memberId,
    Future<void> Function() reload,
  ) {
    if (visible.isEmpty) {
      return _complaintList(context, [Center(child: Text(context.t('empty')))]);
    }

    Widget card(Complaint row) => Padding(
      key: ValueKey(row.id),
      padding: const EdgeInsets.only(bottom: 10),
      child: _OfficerCard(
        item: row,
        repo: widget.repo,
        memberId: memberId,
        expanded: _expanded == row.id,
        toggle: () =>
            setState(() => _expanded = _expanded == row.id ? null : row.id),
        reload: reload,
        statusSaved: (status) => setState(() => _filter = status),
      ),
    );

    final anchor = visible.indexWhere((row) => row.id == _anchorId);
    final split = anchor < 0 ? 0 : anchor;
    return CustomScrollView(
      key: ValueKey(_anchorId),
      center: _noticeAnchor,
      physics: alwaysScrollablePhysics(context),
      slivers: [
        if (split > 0)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverList.builder(
              itemCount: split,
              itemBuilder: (context, index) => card(visible[split - index - 1]),
            ),
          ),
        SliverPadding(
          key: _noticeAnchor,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          sliver: SliverList.builder(
            itemCount: visible.length - split,
            itemBuilder: (context, index) => card(visible[split + index]),
          ),
        ),
      ],
    );
  }

  Future<OfficerComplaints> _load() async {
    final data = await widget.repo.officerComplaints();
    if (mounted && widget.id != null && !_noticeOpened) {
      final index = data.complaints.indexWhere((item) => item.id == widget.id);
      if (index < 0) throw const AppException('complaint_not_found');
      _noticeOpened = true;
      final row = data.complaints[index];
      _expanded = row.id;
      _filter = row.status;
      _anchorId = row.id;
    }
    return data;
  }
}

class _OfficerCard extends StatefulWidget {
  const _OfficerCard({
    required this.item,
    required this.repo,
    required this.memberId,
    required this.expanded,
    required this.toggle,
    required this.reload,
    required this.statusSaved,
  });
  final Complaint item;
  final Repository repo;
  final String? memberId;
  final bool expanded;
  final VoidCallback toggle;
  final Future<void> Function() reload;
  final ValueChanged<ComplaintStatus> statusSaved;

  @override
  State<_OfficerCard> createState() => _OfficerCardState();
}

class _OfficerCardState extends State<_OfficerCard> {
  final _reply = TextEditingController();
  final _replyForm = GlobalKey<FormState>();
  ComplaintStatus? _choice;
  bool _working = false;

  @override
  void didUpdateWidget(covariant _OfficerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.status != widget.item.status) _choice = null;
  }

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _change(
    Future<void> Function() run, {
    VoidCallback? saved,
  }) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await run();
      if (mounted) saved?.call();
      await widget.reload();
    } catch (error) {
      if (mounted) showSnack(context, context.tr(_errorKey(error)));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _confirm(
    String title,
    String message,
    Future<void> Function() run,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t(title)),
        content: Text(context.t(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('delete')),
          ),
        ],
      ),
    );
    if (mounted && yes == true) await _change(run);
  }

  Future<void> _call(String phone) async {
    try {
      if (!await launchUrl(Uri(scheme: 'tel', path: phone))) {
        throw const AppException('error_generic');
      }
    } catch (error) {
      if (mounted) showSnack(context, context.tr(_errorKey(error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = _choice ?? item.status;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: _working ? null : widget.toggle,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              item.ticket,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              _dateTime(context, item.createdAt),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            _StatusBadge(item.status),
                          ],
                        ),
                      ),
                      if (widget.expanded)
                        PopupMenuButton<String>(
                          enabled: !_working,
                          onSelected: (_) => _confirm(
                            'complaint_delete',
                            'complaint_confirm_delete',
                            () => widget.repo.deleteComplaint(item.id!),
                          ),
                          itemBuilder: (context) => [
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(context.tr('complaint_delete')),
                            ),
                          ],
                        )
                      else
                        const Icon(Icons.expand_more),
                    ],
                  ),
                  if (!widget.expanded) ...[
                    const SizedBox(height: 6),
                    Text([?item.sender, ?item.club].join(' · ')),
                    Text(item.title),
                  ],
                ],
              ),
            ),
          ),
          if (widget.expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SectionTitle('complaint_sender'),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (item.sender != null) Text(item.sender!),
                      Text(
                        context.t(
                          item.fromClub ? 'complaint_club' : 'complaint_public',
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  if (item.club != null) Text(item.club!),
                  if (item.phone case final phone? when phone.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => _call(phone),
                        icon: const Icon(Icons.call_outlined),
                        label: Text(phone),
                      ),
                    ),
                  const SizedBox(height: 12),
                  _SectionTitle('complaint_title'),
                  Text(item.title),
                  const SizedBox(height: 12),
                  _SectionTitle('complaint_description'),
                  Text(item.body ?? ''),
                  if (item.files.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _Attachments(repo: widget.repo, files: item.files),
                  ],
                  const Divider(height: 24),
                  _SectionTitle('complaint_reply'),
                  for (final reply in item.replies)
                    _ReplyText(
                      reply: reply,
                      onLongPress:
                          !_working &&
                              reply.id != null &&
                              reply.authorId != null &&
                              reply.authorId == widget.memberId
                          ? () => _confirm(
                              'complaint_delete_reply',
                              'complaint_confirm_reply',
                              () => widget.repo.deleteComplaintReply(reply.id!),
                            )
                          : null,
                    ),
                  Form(
                    key: _replyForm,
                    child: TextFormField(
                      controller: _reply,
                      enabled: !_working,
                      minLines: 2,
                      maxLines: 5,
                      decoration: InputDecoration(
                        hintText: context.t('complaint_reply_hint'),
                      ),
                      validator: (value) {
                        final length = (value ?? '').trim().runes.length;
                        return length < 1 || length > 2000
                            ? context.tr('complaint_bad_reply')
                            : null;
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      context.t('complaint_warning'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  FilledButton(
                    onPressed: _working
                        ? null
                        : () {
                            if (!_replyForm.currentState!.validate()) return;
                            final body = _reply.text.trim();
                            _change(
                              () => widget.repo.replyComplaint(item.id!, body),
                              saved: _reply.clear,
                            );
                          },
                    child: Text(context.t('complaint_send_reply')),
                  ),
                  const Divider(height: 24),
                  _SectionTitle('complaint_update'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final status in ComplaintStatus.values)
                        ChoiceChip(
                          selected: selected == status,
                          onSelected: _working
                              ? null
                              : (_) => setState(() => _choice = status),
                          label: Text(context.t(_statusKey(status))),
                        ),
                    ],
                  ),
                  OutlinedButton(
                    onPressed: _working || selected == item.status
                        ? null
                        : () => _change(
                            () => widget.repo.setComplaintStatus(
                              item.id!,
                              selected,
                            ),
                            saved: () => widget.statusSaved(selected),
                          ),
                    child: Text(context.t('complaint_save')),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
