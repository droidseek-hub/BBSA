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
  const AboutPortfolio({super.key, required this.about});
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
        if (name.isEmpty && photo.isEmpty && body.isEmpty)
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
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(paragraph, style: roboto(size: 16, height: 1.55)),
            ),
        const SizedBox(height: 12),
        Text(
          local(context, 'Barisan Pegawai', 'Officers'),
          style: roboto(size: 20, weight: FontWeight.w700),
        ),
      ],
    );
  }
}

class AboutEditorScreen extends StatelessWidget {
  const AboutEditorScreen({super.key});

  @override
  Widget build(BuildContext context) => InnerScaffold(
    title: context.t('about_manage'),
    body: AsyncView<Map<String, dynamic>>(
      load: context.read<Session>().repo.aboutPage,
      builder: (context, about, _) => _AboutForm(about: about),
    ),
  );
}

class _AboutForm extends StatefulWidget {
  const _AboutForm({required this.about});
  final Map<String, dynamic> about;

  @override
  State<_AboutForm> createState() => _AboutFormState();
}

class _AboutFormState extends State<_AboutForm> {
  static const _fields = [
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
      await context.read<Session>().repo.saveAbout(
        {
          for (final item in _controllers.entries)
            item.key: item.value.text.trim(),
        },
        _photo,
        widget.about['photo_path'] as String?,
      );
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
              validator: (value) => (value?.runes.length ?? 0) > limit
                  ? local(context, 'Teks terlalu panjang.', 'Text is too long.')
                  : null,
            ),
          ),
        RedButton(
          label: context.t('save'),
          loading: _busy,
          onPressed: _busy ? null : _save,
        ),
      ],
    ),
  );
}
