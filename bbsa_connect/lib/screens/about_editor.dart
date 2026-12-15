import 'dart:typed_data';

import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../data/photo_encoding.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/photo_crop.dart';
import 'entry_payment.dart';

String _field(Map<String, dynamic> about, String key) =>
    (about[key] as String? ?? '').trim();

String _translated(
  BuildContext context,
  Map<String, dynamic> about,
  String key,
) {
  final ms = _field(about, '${key}_ms');
  final en = _field(about, '${key}_en');
  return context.lang == Lang.ms
      ? (ms.isEmpty ? en : ms)
      : (en.isEmpty ? ms : en);
}

class AboutPortfolio extends StatelessWidget {
  const AboutPortfolio({
    super.key,
    required this.about,
    this.presidents = const [],
  });
  final List<Map<String, dynamic>> presidents;
  final Map<String, dynamic> about;

  @override
  Widget build(BuildContext context) {
    final name = _field(about, 'leader_name');
    final photo = _field(about, 'photo_url');
    final title = _translated(context, about, 'leader_title');
    final body = _translated(context, about, 'body');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: SizedBox(
            width: 205,
            child: AspectRatio(
              aspectRatio: 4 / 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.c.surface2,
                  border: Border.all(color: C.red, width: 3),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: photo.isEmpty
                        ? Center(
                            child: SizedBox(
                              width: 120,
                              child: BbsaImage(
                                'asset:logo',
                                fit: BoxFit.contain,
                              ),
                            ),
                          )
                        : BbsaImage(photo, fit: BoxFit.cover),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (name.isNotEmpty)
          Text(
            name,
            textAlign: TextAlign.center,
            style: roboto(size: 24, weight: FontWeight.w800),
          ),
        if (title.isNotEmpty && (name.isNotEmpty || photo.isNotEmpty))
          Text(title, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        if (presidents.isEmpty && name.isEmpty && photo.isEmpty && body.isEmpty)
          Text(
            local(
              context,
              'Maklumat belum ditambah.',
              'Information has not been added.',
            ),
          ),
        if (body.isNotEmpty)
          for (final paragraph in body.split(
            RegExp(r'\r?\n[ \t]*\r?\n(?:[ \t]*\r?\n)*'),
          ))
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(paragraph, style: roboto(size: 16, height: 1.55)),
            ),
        if (presidents.isNotEmpty) ...[
          Text(
            context.t('club_presidents'),
            style: roboto(size: 18, weight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          for (final row in presidents) _PresidentCard(row),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class AboutEditorScreen extends StatefulWidget {
  const AboutEditorScreen({super.key});

  @override
  State<AboutEditorScreen> createState() => _AboutEditorScreenState();
}

class _AboutEditorScreenState extends State<AboutEditorScreen> {
  // Keep the initial draft intact when returning from managing presidents.
  Map<String, dynamic>? _initial;

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('about_manage'),
    body: AsyncView<Map<String, dynamic>>(
      load: () async =>
          _initial ??= await context.read<Session>().repo.aboutPage(),
      builder: (context, about, _) => _AboutForm(about: about),
    ),
  );
}

class _AboutForm extends StatefulWidget {
  const _AboutForm({required this.about, this.newSort});
  final int? newSort;
  final Map<String, dynamic> about;

  @override
  State<_AboutForm> createState() => _AboutFormState();
}

class _AboutFormState extends State<_AboutForm> {
  bool get _president => widget.newSort != null;
  late final _fields = _president
      ? const [
          ('name', 120, 'Nama', 'Name'),
          ('club_name', 120, 'Nama kelab', 'Club name'),
        ]
      : const [
          ('leader_name', 120, 'Nama pemimpin', 'Leader name'),
          ('leader_title_ms', 60, 'Jawatan (BM)', 'Title (Malay)'),
          ('leader_title_en', 60, 'Jawatan (EN)', 'Title (English)'),
          ('body_ms', 6000, 'Tentang Kami (BM)', 'About Us (Malay)'),
          ('body_en', 6000, 'Tentang Kami (EN)', 'About Us (English)'),
        ];
  final _form = GlobalKey<FormState>();
  late final _controllers = {
    for (final (key, _, _, _) in _fields)
      key: TextEditingController(text: _field(widget.about, key)),
  };
  Uint8List? _photo;
  bool _busy = false;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final cropped = await cropPhoto(context, bytes, allowSkip: false);
      if (!mounted || cropped == null) return;
      final jpeg = await resizePhoto(cropped, 1200, 85);
      if (!mounted) return;
      if (jpeg.length > 3 * 1024 * 1024) {
        showSnack(
          context,
          local(
            context,
            'Foto terlalu besar (had 3 MB).',
            'Photo is too large (3 MB limit).',
          ),
        );
      } else {
        setState(() => _photo = jpeg);
      }
    } on Exception {
      if (mounted) showSnack(context, context.tr('crop_error'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final valid = _form.currentState!.validate();
    if (_president && !valid) return;
    if (!valid ||
        _fields.any(
          (field) => _controllers[field.$1]!.text.runes.length > field.$2,
        )) {
      showSnack(
        context,
        local(context, 'Teks terlalu panjang.', 'Text is too long.'),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final repo = context.read<Session>().repo;
      final fields = <String, dynamic>{
        for (final item in _controllers.entries)
          item.key: item.value.text.trim(),
      };
      final oldPhoto = widget.about['photo_path'] as String?;
      if (_president) {
        final id = widget.about['id'] as String?;
        if (id == null) fields['sort'] = widget.newSort;
        await repo.saveClubPresident(id, fields, _photo, oldPhoto);
      } else {
        await repo.saveAbout(fields, _photo, oldPhoto);
      }
      if (mounted) {
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        } else {
          GoRouter.maybeOf(context)?.go('/ajk');
        }
      }
    } on AppException catch (error) {
      if (mounted) {
        showSnack(
          context,
          error.code == 'about_too_long'
              ? local(context, 'Teks terlalu panjang.', 'Text is too long.')
              : context.tr(error.code),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_photo case final photo?)
          Center(
            child: Image.memory(
              photo,
              width: 112,
              height: 140,
              fit: BoxFit.cover,
            ),
          )
        else if (widget.about['photo_url'] case final String url)
          Center(
            child: SizedBox(width: 112, height: 140, child: BbsaImage(url)),
          ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _pick,
          icon: const Icon(Icons.photo_outlined),
          label: Text(local(context, 'Pilih foto', 'Choose photo')),
        ),
        for (final (key, limit, ms, en) in _fields)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextFormField(
              controller: _controllers[key],
              enabled: !_busy,
              maxLength: limit,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              minLines: limit == 6000 ? 4 : 1,
              maxLines: limit == 6000 ? 8 : 1,
              decoration: filledFieldDecoration(
                context,
                label: local(context, ms, en),
              ),
              validator: (value) {
                if (_president) {
                  final n = (value ?? '')
                      .trim()
                      .replaceAll(RegExp(r'\s+'), ' ')
                      .runes
                      .length;
                  return n < 2 || n > limit ? context.tr('bad_$key') : null;
                }
                return (value?.runes.length ?? 0) > limit
                    ? local(
                        context,
                        'Teks terlalu panjang.',
                        'Text is too long.',
                      )
                    : null;
              },
            ),
          ),
        RedButton(
          label: context.t('save'),
          loading: _busy,
          onPressed: _busy ? null : _save,
        ),
        if (!_president &&
            context.select((Session s) => s.allows('association.manage')))
          TextButton(
            onPressed: _busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const _Presidents(),
                    ),
                  ),
            child: Text(context.t('club_presidents')),
          ),
      ],
    ),
  );
}

typedef _President = Map<String, dynamic>;

class _PresidentCard extends StatelessWidget {
  const _PresidentCard(this.row, {this.actions});
  final _President row;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final name = _field(row, 'name');
    final url = _field(row, 'photo_url');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SurfaceCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  Semantics(
                    image: true,
                    label: name,
                    excludeSemantics: true,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 80,
                        height: 100,
                        child: url.isEmpty
                            ? const BbsaImage('asset:logo', fit: BoxFit.contain)
                            : BbsaImage(url),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: roboto(size: 16, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          context.t('position_pengerusi'),
                          style: roboto(size: 13, color: context.c.grey),
                        ),
                        Text(_field(row, 'club_name'), style: roboto(size: 14)),
                      ],
                    ),
                  ),
                ],
              ),
              ?actions,
            ],
          ),
        ),
      ),
    );
  }
}

class _Presidents extends StatefulWidget {
  const _Presidents();
  @override
  State<_Presidents> createState() => _PresidentsState();
}

class _PresidentsState extends State<_Presidents> {
  bool _busy = false;
  Repository get repo => context.read<Session>().repo;

  Future<void> _change(
    Future<void> Function() action,
    Future<void> Function() reload,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on AppException catch (e) {
      if (mounted) showSnack(context, context.tr(e.code));
    } finally {
      if (mounted) await reload();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _move(List<_President> rows, int i, int j) async {
    final ordered = [...rows];
    ordered.insert(j, ordered.removeAt(i));
    // Equal sort values are legal. Give tied rows distinct positions.
    final sorts = rows.map((row) => row['sort'] as int).toList();
    for (var k = 1; k < sorts.length; k++) {
      if (sorts[k] <= sorts[k - 1]) sorts[k] = sorts[k - 1] + 1;
    }
    for (var k = 0; k < ordered.length; k++) {
      if (ordered[k]['sort'] != sorts[k]) {
        await repo.moveClubPresident(ordered[k]['id'] as String, sorts[k]);
      }
    }
  }

  bool _confirming = false;

  Future<void> _delete(_President row, Future<void> Function() reload) async {
    if (_busy || _confirming) return;
    _confirming = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(context.t('delete')),
        content: Text("${row['name']}\n${row['club_name']}"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(context.t('delete')),
          ),
        ],
      ),
    );
    _confirming = false;
    if (ok == true && mounted) {
      await _change(
        () => repo.deleteClubPresident(
          row['id'] as String,
          row['photo_path'] as String?,
        ),
        reload,
      );
    }
  }

  Future<void> _edit(List<_President> rows, [_President? row]) async {
    if (_busy) return;
    setState(() => _busy = true);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => InnerScaffold(
          title: context.t('club_presidents'),
          body: _AboutForm(
            about: row ?? {},
            newSort: rows.isEmpty ? 0 : (rows.last['sort'] as int) + 1,
          ),
        ),
      ),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('club_presidents'),
    body: AsyncView<List<_President>>(
      load: repo.clubPresidents,
      builder: (context, rows, reload) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_busy) const LinearProgressIndicator(),
          for (var i = 0; i < rows.length; i++)
            _PresidentCard(
              rows[i],
              actions: Wrap(
                children: [
                  IconButton(
                    tooltip: local(context, 'Naik', 'Move up'),
                    onPressed: _busy || i == 0
                        ? null
                        : () => _change(() => _move(rows, i, i - 1), reload),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: local(context, 'Turun', 'Move down'),
                    onPressed: _busy || i == rows.length - 1
                        ? null
                        : () => _change(() => _move(rows, i, i + 1), reload),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                  IconButton(
                    tooltip: context.t('edit'),
                    onPressed: _busy ? null : () => _edit(rows, rows[i]),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: context.t('delete'),
                    onPressed: _busy ? null : () => _delete(rows[i], reload),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          RedButton(
            label: context.t('contact_add'),
            onPressed: _busy ? null : () => _edit(rows),
          ),
        ],
      ),
    ),
  );
}
