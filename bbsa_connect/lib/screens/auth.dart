import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'home.dart' show BrandTitle;

/// Logo + wordmark used on the log-in and first-launch screens.
class _Brand extends StatelessWidget {
  const _Brand({this.logo = 182});
  final double logo;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(width: logo, height: logo, child: const BbsaImage('asset:logo', fit: BoxFit.contain)),
        const SizedBox(height: 18),
        const BrandTitle(size: 45),
        const SizedBox(height: 4),
        Text('BINTULU BOULES SPORT ASSOCIATION', style: roboto(size: 14, weight: FontWeight.w500, spacing: 2.15)),
      ],
    );
  }
}

/// Dark background with the soft red glow seen behind the log-in screen.
class _AuthBackground extends StatelessWidget {
  const _AuthBackground({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.9, -1.05),
          radius: 0.9,
          colors: [Color(0x3A7A0811), Colors.black],
        ),
      ),
      child: child,
    );
  }
}

// ------------------------------------------------------------------ language
class LanguageScreen extends StatelessWidget {
  const LanguageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.read<AppSettings>();
    Widget option(Lang lang, String label, String sub) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Material(
            color: C.surface2,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => settings.setLang(lang),
              child: SizedBox(
                height: 64,
                child: Row(
                  children: [
                    const SizedBox(width: 20),
                    const Icon(Icons.language_rounded, color: C.red),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: roboto(size: 17, weight: FontWeight.w700)),
                          Text(sub, style: roboto(size: 13, color: C.grey)),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: C.white),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
          ),
        );
    return Scaffold(
      body: _AuthBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  const _Brand(logo: 150),
                  const SizedBox(height: 44),
                  Text('Pilih Bahasa / Choose Language', style: roboto(size: 18, weight: FontWeight.w700)),
                  const SizedBox(height: 20),
                  option(Lang.ms, 'Bahasa Melayu', 'Teruskan dalam Bahasa Melayu'),
                  option(Lang.en, 'English', 'Continue in English'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------- login
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _id = TextEditingController();
  final _pw = TextEditingController();
  bool _hide = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_id.text.trim().isEmpty || _pw.text.isEmpty) {
      setState(() => _error = context.tr('login_fill'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<Session>().signIn(_id.text, _pw.text);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = context.tr(e.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _AuthBackground(
        child: SafeArea(
          child: FormLayout(
            fields: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
              child: AutofillGroup(
                child: Column(
                  children: [
                    const _Brand(),
                    const SizedBox(height: 50),
                    DarkField(
                      controller: _id,
                      hint: context.t('id_hint'),
                      icon: Icons.phone_outlined,
                      height: 68,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.username],
                    ),
                    const SizedBox(height: 14),
                    DarkField(
                      controller: _pw,
                      hint: context.t('password'),
                      icon: Icons.lock,
                      height: 68,
                      obscure: _hide,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submit(),
                      autofillHints: const [AutofillHints.password],
                      suffix: Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: IconButton(
                          tooltip: context.t(
                            _hide ? 'show_password' : 'hide_password',
                          ),
                          onPressed: () => setState(() => _hide = !_hide),
                          icon: Icon(
                            _hide
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: C.white,
                            size: 26,
                          ),
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      _ErrorBanner(text: _error!, onRetry: _submit),
                    ],
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: () => context.push('/lupa'),
                      style: TextButton.styleFrom(foregroundColor: C.white),
                      child: Text(context.t('forgot'), style: roboto(size: 17)),
                    ),
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        const Expanded(
                          child: Divider(
                            color: Color(0xFF3A3A3A),
                            thickness: 1,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: Text(
                            context.t('or'),
                            style: roboto(
                              size: 16,
                              color: const Color(0xFFCFCFCF),
                            ),
                          ),
                        ),
                        const Expanded(
                          child: Divider(
                            color: Color(0xFF3A3A3A),
                            thickness: 1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 69,
                      width: double.infinity,
                      child: Material(
                        color: C.panel,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => context.push('/daftar'),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.person_add_alt_1,
                                color: C.ink,
                                size: 26,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                context.t('register_new'),
                                style: roboto(
                                  size: 18.5,
                                  weight: FontWeight.w700,
                                  color: C.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: RedButton(
              label: context.t('login'),
              onPressed: _submit,
              loading: _busy,
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.text, this.onRetry});
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: const Color(0x33E00F14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: C.red.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: C.red, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: roboto(size: 14))),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: C.white),
              child: Text(
                context.t('retry'),
                style: roboto(size: 14, weight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------- new member application
class ApplyScreen extends StatefulWidget {
  const ApplyScreen({super.key});
  @override
  State<ApplyScreen> createState() => _ApplyScreenState();
}

class _ApplyScreenState extends State<ApplyScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _ic = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _statusForm = GlobalKey<FormState>();
  final _ref = TextEditingController();
  String _gender = 'L';
  int _tab = 0;
  bool _submitting = false;
  bool _checking = false;
  bool get _busy => _submitting || _checking;
  String? _reference;
  AppException? _submitError;
  String? _statusError;
  ApplicationStatusResult? _checked;

  String? _fieldError(String field) =>
      _submitError?.detail == field ? context.tr(_submitError!.code) : null;

  void _clearFieldError(String field) {
    if (_submitError?.detail == field) setState(() => _submitError = null);
  }

  @override
  void dispose() {
    for (final c in [_name, _ic, _phone, _email, _ref]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      final ref = await context.read<Session>().repo.submitApplication(
        ApplicationInput(
          fullName: _name.text,
          icNo: _ic.text,
          phone: _phone.text,
          email: _email.text,
          gender: _gender,
        ),
      );
      if (mounted) setState(() => _reference = ref);
    } on AppException catch (e) {
      if (mounted) setState(() => _submitError = e);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _check() async {
    if (_busy) return;
    final valid = _statusForm.currentState!.validate();
    setState(() {
      _statusError = null;
      _checked = null;
      _checking = valid;
    });
    if (!valid) return;
    FocusScope.of(context).unfocus();
    try {
      final s = await context.read<Session>().repo.applicationStatus(_ref.text);
      if (mounted) setState(() => _checked = s);
    } on AppException catch (e) {
      if (mounted) setState(() => _statusError = e.code);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  String _statusText(ApplicationStatus s) => switch (s) {
    ApplicationStatus.pending => context.t('app_pending'),
    ApplicationStatus.approved => context.t('app_approved'),
    ApplicationStatus.rejected => context.t('app_rejected'),
  };

  Widget _applicationForm(BuildContext context) {
    String? req(String? v) =>
        (v == null || v.trim().isEmpty) ? context.tr('required') : null;
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DarkField(
              controller: _name,
              forceErrorText: _fieldError('full_name'),
              onChanged: (_) => _clearFieldError('full_name'),
              hint: context.t('f_full_name'),
              persistentLabel: true,
              icon: Icons.person_outline,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.name],
              validator: req,
            ),
            const SizedBox(height: 18),
            DarkField(
              controller: _ic,
              forceErrorText: _fieldError('ic_no'),
              onChanged: (_) => _clearFieldError('ic_no'),
              hint: context.t('f_ic'),
              persistentLabel: true,
              icon: Icons.badge_outlined,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              validator: (v) =>
                  (v ?? '').replaceAll(RegExp(r'\D'), '').length == 12
                  ? null
                  : context.tr('invalid_ic'),
            ),
            const SizedBox(height: 18),
            DarkField(
              controller: _phone,
              forceErrorText: _fieldError('phone'),
              onChanged: (_) => _clearFieldError('phone'),
              hint: context.t('f_phone'),
              persistentLabel: true,
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.telephoneNumber],
              validator: (v) {
                final d = (v ?? '').replaceAll(RegExp(r'\D'), '');
                return d.length >= 9 && d.length <= 12
                    ? null
                    : context.tr('invalid_phone');
              },
            ),
            const SizedBox(height: 18),
            DarkField(
              controller: _email,
              forceErrorText: _fieldError('email'),
              onChanged: (_) => _clearFieldError('email'),
              hint: context.t('f_email'),
              persistentLabel: true,
              icon: Icons.mail_outline,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.email],
              validator: (v) =>
                  RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                      .hasMatch((v ?? '').trim())
                  ? null
                  : context.tr('invalid_email'),
            ),
            const SizedBox(height: 18),
            Text(
              context.t('f_gender'),
              style: roboto(
                size: 14,
                weight: FontWeight.w600,
                color: _fieldError('gender') == null ? C.white : C.redText,
              ),
            ),
            const SizedBox(height: 8),
            PillTabs(
              labels: [context.t('lelaki'), context.t('wanita')],
              index: _gender == 'L' ? 0 : 1,
              height: 46,
              fontSize: 16,
              onChanged: (i) => setState(() {
                _gender = i == 0 ? 'L' : 'W';
                if (_submitError?.detail == 'gender') _submitError = null;
              }),
            ),
            if (_fieldError('gender') case final error?)
              Text(error, style: roboto(size: 13, color: C.redText)),
            if (_submitError case AppException(:final code, detail: null)) ...[
              const SizedBox(height: 14),
              _ErrorBanner(
                text: context.t(code),
                onRetry: _busy ? null : _submit,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusLookup(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Form(
        key: _statusForm,
        child: DarkField(
          controller: _ref,
          hint: context.t('apply_ref'),
          persistentLabel: true,
          icon: Icons.tag,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _check(),
          validator: (value) {
            final reference = (value ?? '').trim();
            if (reference.isEmpty) return context.tr('required');
            final uuid = RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
              caseSensitive: false,
            );
            return uuid.hasMatch(reference)
                ? null
                : context.tr('application_reference_not_found');
          },
        ),
      ),
      const SizedBox(height: 14),
      if (_statusError != null) ...[
        const SizedBox(height: 12),
        _ErrorBanner(
          text: context.tr(_statusError!),
          onRetry: _busy ? null : _check,
        ),
      ],
      if (_checked case final result?) ...[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: C.surface2,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    switch (result.status) {
                      ApplicationStatus.pending => Icons.hourglass_top_rounded,
                      ApplicationStatus.approved => Icons.check_circle_outline,
                      ApplicationStatus.rejected => Icons.info_outline,
                    },
                    color: switch (result.status) {
                      ApplicationStatus.pending => C.amber,
                      ApplicationStatus.approved => C.green,
                      ApplicationStatus.rejected => C.red,
                    },
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_statusText(result.status), style: roboto(size: 15)),
                        if (result.status == ApplicationStatus.approved &&
                            result.memberNo != null)
                          SelectableText(context.t('application_member_no', {
                            'no': result.memberNo!,
                          })),
                        if (result.reviewedAt case final reviewedAt?)
                          Text(context.t('application_reviewed_at', {
                            'date': fmtDate(context.lang, reviewedAt.toLocal()),
                          })),
                        if (result.status == ApplicationStatus.rejected &&
                            result.reviewNote != null)
                          Text(result.reviewNote!),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    return InnerScaffold(
      title: context.t('apply_title'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: _reference != null
              ? _Submitted(
                  reference: _reference!,
                  status: _statusText(ApplicationStatus.pending),
                )
              : FormLayout(
                  fields: SingleChildScrollView(
                    padding: Ui.pagePadding,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PillTabs(
                          labels: [
                            context.t('apply_tab'),
                            context.t('check_status'),
                          ],
                          index: _tab,
                          height: 50,
                          fontSize: 15,
                          onChanged: (index) {
                            if (_busy || index == _tab) return;
                            FocusScope.of(context).unfocus();
                            setState(() => _tab = index);
                          },
                        ),
                        const SizedBox(height: 16),
                        _ApplicationPanel(
                          icon: _tab == 0
                              ? Icons.person_outline
                              : Icons.search_outlined,
                          title: context.t(
                            _tab == 0 ? 'apply_details' : 'check_app',
                          ),
                          description: context.t(
                            _tab == 0 ? 'apply_intro' : 'check_app_intro',
                          ),
                          child: _tab == 0
                              ? _applicationForm(context)
                              : _statusLookup(context),
                        ),
                      ],
                    ),
                  ),
                  actions: _tab == 0
                      ? RedButton(
                          label: context.t('apply_submit'),
                          onPressed: _submit,
                          loading: _submitting,
                        )
                      : OutlinedButton(
                          onPressed: _busy ? null : _check,
                          child: _checking
                              ? SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    semanticsLabel: context.t('loading'),
                                  ),
                                )
                              : Text(context.t('check_status')),
                        ),
                ),
        ),
      ),
    );
  }
}

class _ApplicationPanel extends StatelessWidget {
  const _ApplicationPanel({
    required this.icon,
    required this.title,
    required this.description,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: C.surface,
        border: Border.all(color: C.border),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: C.surface2,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: C.red, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: roboto(size: 19, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            description,
            style: roboto(size: 14, color: C.grey, height: 1.4),
          ),
          const SizedBox(height: 22),
          child,
        ],
      ),
    );
  }
}

class _Submitted extends StatelessWidget {
  const _Submitted({required this.reference, required this.status});
  final String reference;
  final String status;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 24),
        const Icon(Icons.check_circle, color: C.green, size: 72),
        const SizedBox(height: 16),
        Text(
          context.t('apply_sent'),
          textAlign: TextAlign.center,
          style: roboto(size: 22, weight: FontWeight.w700),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: C.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.t('apply_ref'),
                style: roboto(size: 13, color: C.grey),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      reference,
                      style: roboto(size: 15, weight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: context.t('copy_apply_ref'),
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: reference));
                      if (context.mounted) {
                        showSnack(context, context.tr('apply_ref_copied'));
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(
                    Icons.hourglass_top_rounded,
                    color: C.amber,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(status, style: roboto(size: 15))),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          context.t('apply_ref_hint'),
          style: roboto(size: 13, color: C.grey),
        ),
        const SizedBox(height: 28),
        RedButton(
          label: context.t('done'),
          onPressed: () => context.go('/login'),
          height: 54,
        ),
      ],
    );
  }
}

// ----------------------------------------------------------- forgot password
class ForgotScreen extends StatefulWidget {
  const ForgotScreen({super.key});
  @override
  State<ForgotScreen> createState() => _ForgotScreenState();
}

class _ForgotScreenState extends State<ForgotScreen> {
  final _id = TextEditingController();
  final _last4 = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _sentTo;

  @override
  void dispose() {
    _id.dispose();
    _last4.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_id.text.trim().isEmpty || _last4.text.trim().length != 4) {
      setState(() => _error = context.tr('not_verified'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = await context.read<Session>().repo.requestPasswordReset(_id.text, _last4.text);
      setState(() => _sentTo = email);
    } on AppException catch (e) {
      setState(() => _error = context.tr(e.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return InnerScaffold(
      title: context.t('reset_title'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(19, 8, 19, 32),
        children: [
          if (_sentTo != null) ...[
            const SizedBox(height: 24),
            const Icon(Icons.mark_email_read_outlined, color: C.green, size: 64),
            const SizedBox(height: 16),
            Text(context.t('link_sent', {'email': _sentTo!}), textAlign: TextAlign.center, style: roboto(size: 16)),
            const SizedBox(height: 28),
            RedButton(label: context.t('done'), onPressed: () => context.go('/login'), height: 54),
          ] else ...[
            Text(context.t('reset_intro'), style: roboto(size: 15, color: const Color(0xFFCFCFCF), height: 1.4)),
            const SizedBox(height: 20),
            DarkField(controller: _id, hint: context.t('id_hint'), icon: Icons.phone_outlined),
            const SizedBox(height: 12),
            DarkField(
              controller: _last4,
              hint: context.t('phone_last4'),
              icon: Icons.pin_outlined,
              keyboardType: TextInputType.number,
              maxLength: 4,
            ),
            if (_error != null) ...[const SizedBox(height: 12), _ErrorBanner(text: _error!, onRetry: _send)],
            const SizedBox(height: 24),
            RedButton(label: context.t('send_link'), onPressed: _send, loading: _busy, height: 56, radius: 14),
          ],
        ],
      ),
    );
  }
}

/// Shown after the member opens the reset link from their email.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({super.key});
  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _pw.dispose();
    _pw2.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final session = context.read<Session>();
    try {
      await session.repo.updatePassword(_pw.text);
      if (!mounted) return;
      showSnack(context, context.tr('password_updated'));
      session.recoveryDone();
      await session.refresh();
    } on AppException catch (e) {
      if (mounted) showSnack(context, context.tr(e.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return InnerScaffold(
      title: context.t('new_password_title'),
      body: Form(
        key: _form,
        child: FormLayout(
          fields: ListView(
            padding: Ui.pagePadding,
            children: [
              DarkField(
                controller: _pw,
                hint: context.t('new_password'),
                icon: Icons.lock_outline,
                obscure: true,
                validator: (v) =>
                    (v ?? '').length < 8 ? context.tr('password_short') : null,
              ),
              const SizedBox(height: 12),
              DarkField(
                controller: _pw2,
                hint: context.t('confirm_password'),
                icon: Icons.lock_outline,
                obscure: true,
                validator: (v) =>
                    v != _pw.text ? context.tr('password_mismatch') : null,
              ),
            ],
          ),
          actions: RedButton(
            label: context.t('save_password'),
            onPressed: _save,
            loading: _busy,
          ),
        ),
      ),
    );
  }
}
