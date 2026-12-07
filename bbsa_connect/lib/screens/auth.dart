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
    final top = topInset(context);
    return Scaffold(
      body: _AuthBackground(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(19, top + 53, 19, 24),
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
                      onPressed: () => setState(() => _hide = !_hide),
                      icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: C.white, size: 26),
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  _ErrorBanner(text: _error!, onRetry: _submit),
                ],
                const SizedBox(height: 34),
                RedButton(label: context.t('login'), onPressed: _submit, loading: _busy, height: 68, radius: 16, fontSize: 18.5),
                const SizedBox(height: 14),
                TextButton(
                  onPressed: () => context.push('/lupa'),
                  style: TextButton.styleFrom(foregroundColor: C.white),
                  child: Text(context.t('forgot'), style: roboto(size: 17)),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    const Expanded(child: Divider(color: Color(0xFF3A3A3A), thickness: 1)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Text(context.t('or'), style: roboto(size: 16, color: const Color(0xFFCFCFCF))),
                    ),
                    const Expanded(child: Divider(color: Color(0xFF3A3A3A), thickness: 1)),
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
                          const Icon(Icons.person_add_alt_1, color: C.ink, size: 26),
                          const SizedBox(width: 12),
                          Text(context.t('register_new'), style: roboto(size: 18.5, weight: FontWeight.w700, color: C.ink)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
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
              child: Text(context.t('retry'), style: roboto(size: 14, weight: FontWeight.w700)),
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
  final _ref = TextEditingController();
  String _gender = 'L';
  bool _busy = false;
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
    setState(() {
      _busy = true;
      _submitError = null;
    });
    try {
      final ref = await context.read<Session>().repo.submitApplication(ApplicationInput(
            fullName: _name.text,
            icNo: _ic.text,
            phone: _phone.text,
            email: _email.text,
            gender: _gender,
          ));
      if (mounted) setState(() => _reference = ref);
    } on AppException catch (e) {
      if (mounted) setState(() => _submitError = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    if (_busy || _ref.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _statusError = null;
      _checked = null;
    });
    try {
      final s = await context.read<Session>().repo.applicationStatus(_ref.text);
      if (mounted) setState(() => _checked = s);
    } on AppException catch (e) {
      if (mounted) setState(() => _statusError = e.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _statusText(ApplicationStatus s) => switch (s) {
        ApplicationStatus.pending => context.t('app_pending'),
        ApplicationStatus.approved => context.t('app_approved'),
        ApplicationStatus.rejected => context.t('app_rejected'),
      };

  @override
  Widget build(BuildContext context) {
    String? req(String? v) => (v == null || v.trim().isEmpty) ? context.tr('required') : null;
    return InnerScaffold(
      title: context.t('apply_title'),
      body: _reference != null
          ? _Submitted(reference: _reference!, status: _statusText(ApplicationStatus.pending))
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(19, 8, 19, 32),
                children: [
                  DarkField(
                    controller: _name,
                    hint: context.t('f_full_name'),
                    icon: Icons.person_outline,
                    validator: req,
                    forceErrorText: _fieldError('full_name'),
                    onChanged: (_) => _clearFieldError('full_name'),
                  ),
                  const SizedBox(height: 12),
                  DarkField(
                    controller: _ic,
                    hint: context.t('f_ic'),
                    icon: Icons.badge_outlined,
                    keyboardType: TextInputType.number,
                    forceErrorText: _fieldError('ic_no'),
                    onChanged: (_) => _clearFieldError('ic_no'),
                    validator: (v) => (v ?? '').replaceAll(RegExp(r'\D'), '').length == 12 ? null : context.tr('invalid_ic'),
                  ),
                  const SizedBox(height: 12),
                  DarkField(
                    controller: _phone,
                    hint: context.t('f_phone'),
                    icon: Icons.phone_outlined,
                    keyboardType: TextInputType.phone,
                    forceErrorText: _fieldError('phone'),
                    onChanged: (_) => _clearFieldError('phone'),
                    validator: (v) {
                      final d = (v ?? '').replaceAll(RegExp(r'\D'), '');
                      return d.length >= 9 && d.length <= 12 ? null : context.tr('invalid_phone');
                    },
                  ),
                  const SizedBox(height: 12),
                  DarkField(
                    controller: _email,
                    hint: context.t('f_email'),
                    icon: Icons.mail_outline,
                    keyboardType: TextInputType.emailAddress,
                    forceErrorText: _fieldError('email'),
                    onChanged: (_) => _clearFieldError('email'),
                    validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim())
                        ? null
                        : context.tr('invalid_email'),
                  ),
                  const SizedBox(height: 18),
                  Text(context.t('f_gender'), style: roboto(size: 14, color: _fieldError('gender') == null ? C.grey : C.red)),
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
                    Text(error, style: roboto(size: 13, color: C.red)),
                  if (_submitError case AppException(:final code, detail: null)) ...[
                    const SizedBox(height: 14),
                    _ErrorBanner(text: context.t(code), onRetry: _submit),
                  ],
                  const SizedBox(height: 26),
                  RedButton(label: context.t('apply_submit'), onPressed: _submit, loading: _busy, height: 58, radius: 14),
                  const SizedBox(height: 36),
                  Text(context.t('check_app'), style: roboto(size: 16, weight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  DarkField(controller: _ref, hint: context.t('apply_ref'), icon: Icons.tag),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: _busy ? null : _check,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: C.white,
                      side: const BorderSide(color: C.border),
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(context.t('check_status'), style: roboto(size: 16, weight: FontWeight.w600)),
                  ),
                  if (_statusError case final code?) ...[
                    const SizedBox(height: 12),
                    Text(context.t(code), style: roboto(size: 15, color: C.red)),
                  ],
                  if (_checked case final result?) ...[
                    const SizedBox(height: 12),
                    Text(_statusText(result.status), style: roboto(size: 15, color: C.white)),
                    if (result.status == ApplicationStatus.approved && result.memberNo != null)
                      SelectableText(context.t('application_member_no', {'no': result.memberNo!})),
                    if (result.reviewedAt case final reviewedAt?)
                      Text(context.t('application_reviewed_at', {'date': fmtDate(context.lang, reviewedAt.toLocal())})),
                    if (result.status == ApplicationStatus.rejected && result.reviewNote != null)
                      Text(result.reviewNote!),
                  ],
                ],
              ),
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
        Text(context.t('apply_sent'), textAlign: TextAlign.center, style: roboto(size: 22, weight: FontWeight.w700)),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.t('apply_ref'), style: roboto(size: 13, color: C.grey)),
              const SizedBox(height: 4),
              SelectableText(reference, style: roboto(size: 15, weight: FontWeight.w700)),
              const SizedBox(height: 14),
              Row(children: [
                const Icon(Icons.hourglass_top_rounded, color: C.amber, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(status, style: roboto(size: 15))),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(context.t('apply_ref_hint'), style: roboto(size: 13, color: C.grey)),
        const SizedBox(height: 28),
        RedButton(label: context.t('done'), onPressed: () => context.go('/login'), height: 54),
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
        child: ListView(
          padding: const EdgeInsets.fromLTRB(19, 8, 19, 32),
          children: [
            DarkField(
              controller: _pw,
              hint: context.t('new_password'),
              icon: Icons.lock_outline,
              obscure: true,
              validator: (v) => (v ?? '').length < 8 ? context.tr('password_short') : null,
            ),
            const SizedBox(height: 12),
            DarkField(
              controller: _pw2,
              hint: context.t('confirm_password'),
              icon: Icons.lock_outline,
              obscure: true,
              validator: (v) => v != _pw.text ? context.tr('password_mismatch') : null,
            ),
            const SizedBox(height: 24),
            RedButton(label: context.t('save_password'), onPressed: _save, loading: _busy, height: 56, radius: 14),
          ],
        ),
      ),
    );
  }
}
