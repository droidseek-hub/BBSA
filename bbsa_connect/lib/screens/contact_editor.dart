import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/contact_channels.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';

enum _ContactAction { edit, delete, up, down }

class ContactEditorScreen extends StatefulWidget {
  const ContactEditorScreen({super.key});

  @override
  State<ContactEditorScreen> createState() => _ContactEditorScreenState();
}

class _ContactEditorScreenState extends State<ContactEditorScreen> {
  bool _busy = false;

  Future<void> _change(Future<bool> Function() action) async {
    if (_busy) return;
    final session = context.read<Session>();
    setState(() => _busy = true);
    try {
      if (await action()) session.contactsChanged();
    } on AppException catch (error) {
      // A reorder can fail after some rows have already been updated.
      session.contactsChanged();
      if (mounted) showSnack(context, context.tr(error.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _edit({ContactChannel? channel, required int sort}) async {
    final repo = context.read<Session>().repo;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _ContactForm(
            channel: channel,
            sort: sort,
            save: repo.saveContact,
          ),
        ) ??
        false;
  }

  Future<bool> _delete(ContactChannel channel) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.t('contact_delete_confirm')),
        content: Text(channel.label),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(dialogContext.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.t('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    await context.read<Session>().repo.deleteContact(channel.id!);
    return true;
  }

  Future<bool> _move(
    List<ContactChannel> channels,
    int index,
    int offset,
  ) async {
    final reordered = [...channels];
    reordered.insert(index + offset, reordered.removeAt(index));
    await context.read<Session>().repo.reorderContacts(reordered);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Session>().repo;
    final version = context.select((Session s) => s.contactsVersion);
    return InnerScaffold(
      title: context.t('contact_manage'),
      body: AsyncView<List<ContactChannel>>(
        key: ValueKey(version),
        load: repo.contacts,
        refreshable: true,
        builder: (context, channels, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            RedButton(
              label: context.t('contact_add'),
              onPressed: _busy
                  ? null
                  : () => _change(
                      () => _edit(
                        sort: channels.isEmpty ? 0 : channels.last.sort + 1,
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            if (channels.isEmpty)
              MessageView(icon: Icons.inbox_outlined, text: context.t('empty')),
            for (final (index, channel) in channels.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Material(
                  color: context.c.surface,
                  borderRadius: BorderRadius.circular(14),
                  child: ListTile(
                    leading: Icon(contactIcon(channel.kind), color: C.red),
                    title: Text(channel.label),
                    subtitle: Text(channel.value),
                    trailing: PopupMenuButton<_ContactAction>(
                      enabled: !_busy,
                      onSelected: (action) => _change(
                        () => switch (action) {
                          _ContactAction.edit => _edit(
                            channel: channel,
                            sort: channel.sort,
                          ),
                          _ContactAction.delete => _delete(channel),
                          _ContactAction.up => _move(channels, index, -1),
                          _ContactAction.down => _move(channels, index, 1),
                        },
                      ),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: _ContactAction.edit,
                          child: Text(context.tr('edit')),
                        ),
                        PopupMenuItem(
                          value: _ContactAction.delete,
                          child: Text(context.tr('delete')),
                        ),
                        PopupMenuItem(
                          value: _ContactAction.up,
                          enabled: index > 0,
                          child: Text(context.tr('contact_move_up')),
                        ),
                        PopupMenuItem(
                          value: _ContactAction.down,
                          enabled: index < channels.length - 1,
                          child: Text(context.tr('contact_move_down')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ContactForm extends StatefulWidget {
  const _ContactForm({
    required this.channel,
    required this.sort,
    required this.save,
  });

  final ContactChannel? channel;
  final int sort;
  final Future<void> Function(ContactChannel) save;

  @override
  State<_ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<_ContactForm> {
  final _form = GlobalKey<FormState>();
  late String _kind = widget.channel?.kind ?? contactKinds.first;
  String _label = '';
  String _value = '';
  String? _error;
  bool _saving = false;

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    _form.currentState!.save();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(
        ContactChannel(
          id: widget.channel?.id,
          kind: _kind,
          label: _label,
          value: _value,
          sort: widget.sort,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } on AppException catch (error) {
      if (mounted) setState(() => _error = error.code);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: Text(context.t(widget.channel == null ? 'contact_add' : 'edit')),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _kind,
                isExpanded: true,
                decoration: filledFieldDecoration(
                  context,
                  label: context.t('contact_kind'),
                ),
                items: [
                  for (final kind in contactKinds)
                    DropdownMenuItem(
                      value: kind,
                      child: Text(context.t('contact_$kind')),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _kind = value!),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: widget.channel?.label,
                enabled: !_saving,
                decoration: filledFieldDecoration(
                  context,
                  label: context.t('contact_label'),
                ),
                validator: (label) =>
                    label!.trim().isEmpty ? context.tr('required') : null,
                onSaved: (label) => _label = label!.trim(),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: widget.channel?.value,
                enabled: !_saving,
                decoration: filledFieldDecoration(
                  context,
                  label: context.t('contact_value'),
                ).copyWith(errorMaxLines: 3),
                validator: (value) {
                  final error = contactValueError(_kind, value ?? '');
                  return error == null ? null : context.tr(error);
                },
                onSaved: (value) => _value = value!.trim(),
              ),
              if (_error case final error?)
                Text(
                  context.t(error),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text(context.t('cancel')),
          ),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: Text(context.t('save')),
          ),
        ],
      ),
    );
  }
}
