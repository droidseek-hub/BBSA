part of 'complaints.dart';

class _ComplaintForm extends StatefulWidget {
  const _ComplaintForm({required this.repo, required this.isClub});
  final Repository repo;
  final bool isClub;

  @override
  State<_ComplaintForm> createState() => _ComplaintFormState();
}

class _ComplaintFormState extends State<_ComplaintForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _files = <({String name, Uint8List bytes})>[];
  late Future<(String?, List<PublicClub>)> _clubs = _loadClubs();
  String? _clubId, _error;
  bool _busy = false;

  Future<(String?, List<PublicClub>)> _loadClubs() async {
    if (!widget.isClub) return (null, await widget.repo.publicClubs());
    final club = await widget.repo.myClub();
    if (club == null) throw const AppException('complaint_bad_club');
    return (club.name, const <PublicClub>[]);
  }

  @override
  void dispose() {
    for (final controller in [_name, _phone, _title, _body]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(bool photo) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String originalName;
      final Uint8List raw;
      if (photo) {
        final image = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          imageQuality: 85,
          maxWidth: 2000,
        );
        if (image == null || !mounted) return;
        originalName = image.name;
        raw = await image.readAsBytes();
      } else {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
        );
        if (file == null || !mounted) return;
        originalName = file.name;
        if (originalName.toLowerCase().endsWith('.pdf') &&
            (await file.length() ?? 0) > complaintFileLimit) {
          throw const AppException('complaint_file_size');
        }
        raw = await file.readAsBytes();
      }
      final pdf = originalName.toLowerCase().endsWith('.pdf');
      final bytes = pdf ? raw : await resizePhoto(raw, 2000, 85);
      if (bytes.length > complaintFileLimit) {
        throw const AppException('complaint_file_size');
      }
      final dot = originalName.lastIndexOf('.');
      final stem = dot > 0 ? originalName.substring(0, dot) : originalName;
      final name = pdf ? originalName : '$stem.jpg';
      if (mounted) setState(() => _files.add((name: name, bytes: bytes)));
    } catch (error) {
      if (mounted) setState(() => _error = _errorKey(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final title = _title.text.trim();
    final phone = _phone.text.trim();
    setState(() {
      _error = null;
      _busy = true;
    });
    late final ComplaintSubmission submission;
    try {
      submission = await widget.repo.submitComplaint(
        name: _name.text.trim(),
        phone: phone.isEmpty ? null : phone,
        title: title,
        body: _body.text.trim(),
        clubId: widget.isClub ? null : _clubId,
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _errorKey(error);
          _busy = false;
        });
      }
      return;
    }

    final failures = <({String name, String error})>[];
    final files = List.of(_files);
    var localFailed = false;
    if (!widget.isClub) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final tickets = await _savedTickets(prefs);
        tickets.insert(0, (
          ticket: submission.ticket,
          title: title,
          sentAt: DateTime.now().toUtc().toIso8601String(),
        ));
        await _writeTickets(prefs, tickets);
      } catch (_) {
        localFailed = true;
      }
    }
    for (final (index, file) in files.indexed) {
      try {
        final safe = file.name.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
        final dot = safe.lastIndexOf('.');
        final stem = dot > 0 ? safe.substring(0, dot) : 'bukti';
        final extension = dot >= 0
            ? safe.substring(dot + 1).toLowerCase()
            : 'jpg';
        final name =
            '${index + 1}_${stem.substring(0, stem.length.clamp(0, 60))}.$extension';
        final path = await widget.repo.uploadComplaintFile(
          submission.id,
          submission.uploadCode,
          name,
          file.bytes,
        );
        try {
          await widget.repo.attachComplaintFile(
            submission.id,
            submission.uploadCode,
            path,
          );
        } on AppException catch (error) {
          if (!['error_network', 'complaint_no_file'].contains(error.code)) {
            rethrow;
          }
          await widget.repo.attachComplaintFile(
            submission.id,
            submission.uploadCode,
            path,
          );
        }
      } catch (error) {
        failures.add((name: file.name, error: _errorKey(error)));
      }
    }
    if (!mounted) return;
    final ticket = submission.ticket;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => _ComplaintSent(
          ticket: ticket,
          failures: failures,
          localFailed: localFailed,
        ),
      ),
    );
  }

  String? _length(String? value, int min, int max, String key) {
    final length = (value ?? '').trim().runes.length;
    return length < min || length > max ? context.tr(key) : null;
  }

  String? _validatePhone(String? value) {
    final phone = (value ?? '').trim();
    if (phone.isEmpty && widget.isClub) return null;
    final digits = phone.replaceAll(RegExp(r'[ +\-]'), '');
    return (value ?? '').length <= 20 && RegExp(r'^\d{8,15}$').hasMatch(digits)
        ? null
        : context.tr('complaint_bad_phone');
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String? Function(String?) validate, {
    bool body = false,
    bool phone = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      enabled: !_busy,
      decoration: InputDecoration(
        labelText: context.t(label),
        errorMaxLines: 2,
      ),
      minLines: body ? 4 : 1,
      maxLines: body ? 7 : 1,
      maxLength: body ? 2000 : null,
      maxLengthEnforcement: MaxLengthEnforcement.none,
      keyboardType: phone
          ? TextInputType.phone
          : body
          ? TextInputType.multiline
          : TextInputType.text,
      validator: validate,
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: InnerScaffold(
      title: context.t('complaint_new'),
      showBrandStreak: true,
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(
                _name,
                'complaint_name',
                (value) => _length(value, 2, 80, 'complaint_bad_name'),
              ),
              _field(
                _phone,
                widget.isClub ? 'complaint_phone_optional' : 'complaint_phone',
                _validatePhone,
                phone: true,
              ),
              FutureBuilder(
                future: _clubs,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError) {
                    return Column(
                      children: [
                        Text(context.t(_errorKey(snapshot.error!))),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                  _clubs = _loadClubs();
                                }),
                          child: Text(context.t('retry')),
                        ),
                      ],
                    );
                  }
                  final (own, clubs) = snapshot.data!;
                  if (widget.isClub) {
                    return InputDecorator(
                      decoration: InputDecoration(
                        labelText: context.t('complaint_club'),
                      ),
                      child: Text(own!),
                    );
                  }
                  return DropdownButtonFormField<String>(
                    initialValue: _clubId ?? '',
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.t('complaint_club_optional'),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: '',
                        child: Text(context.t('complaint_none')),
                      ),
                      for (final club in clubs)
                        DropdownMenuItem(
                          value: club.id,
                          child: Text(
                            club.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (id) =>
                              setState(() => _clubId = id == '' ? null : id),
                  );
                },
              ),
              const SizedBox(height: 12),
              _field(
                _title,
                'complaint_title',
                (value) => _length(value, 3, 120, 'complaint_bad_title'),
              ),
              _field(
                _body,
                'complaint_body',
                (value) => _length(value, 10, 2000, 'complaint_bad_body'),
                body: true,
              ),
              _SectionTitle('complaint_files'),
              for (final (index, file) in _files.indexed)
                ListTile(
                  title: Text(file.name),
                  trailing: IconButton(
                    tooltip: context.t('delete'),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _files.removeAt(index)),
                    icon: const Icon(Icons.close),
                  ),
                ),
              if (_files.length < 3)
                PopupMenuButton<bool>(
                  enabled: !_busy,
                  onSelected: _pick,
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: true,
                      child: Text(context.tr('complaint_pick_photo')),
                    ),
                    PopupMenuItem(
                      value: false,
                      child: Text(context.tr('complaint_pick_file')),
                    ),
                  ],
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.attach_file),
                    title: Text(context.t('complaint_add_file')),
                  ),
                )
              else
                Text(context.t('complaint_too_many_files')),
              if (_error case final error?)
                Text(
                  context.t(error),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_error == 'complaint_busy')
                OutlinedButton(
                  onPressed: () => context.push('/hubungi'),
                  child: Text(context.t('complaint_contact')),
                ),
              if (_busy) const LinearProgressIndicator(),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(context.t('complaint_send')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ComplaintSent extends StatelessWidget {
  const _ComplaintSent({
    required this.ticket,
    required this.failures,
    required this.localFailed,
  });
  final String ticket;
  final List<({String name, String error})> failures;
  final bool localFailed;

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('complaint_sent'),
    showBrandStreak: true,
    body: _complaintList(context, [
      SelectableText(
        ticket,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      OutlinedButton.icon(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: ticket));
          if (context.mounted) {
            showSnack(context, context.tr('complaint_copied'));
          }
        },
        icon: const Icon(Icons.copy),
        label: Text(context.t('complaint_copy')),
      ),
      Text(context.t('complaint_keep_ticket'), textAlign: TextAlign.center),
      if (localFailed) Text(context.t('complaint_local_failed')),
      for (final failure in failures)
        Text(
          context.t('complaint_file_failed', {
            'name': failure.name,
            'error': context.t(failure.error),
          }),
        ),
    ]),
  );
}
