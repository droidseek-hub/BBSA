import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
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
        LightBrandStreak(
          child: SizedBox(
            width: logo,
            height: logo,
            child: const BbsaImage('asset:logo', fit: BoxFit.contain),
          ),
        ),
        const SizedBox(height: 18),
        const BrandTitle(size: 34),
        const SizedBox(height: 4),
        Text(
          'BINTULU BOULES SPORT ASSOCIATION',
          textAlign: TextAlign.center,
          style: roboto(size: 14, weight: FontWeight.w500, spacing: 2.15),
        ),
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
      decoration: context.isLight
          ? const BoxDecoration()
          : const BoxDecoration(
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
        color: context.c.surface2,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => settings.setLang(lang),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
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
                      Text(
                        label,
                        style: roboto(size: 17, weight: FontWeight.w700),
                      ),
                      Text(sub, style: roboto(size: 13, color: context.c.grey)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: context.c.text),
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
                  Text(
                    'Pilih Bahasa / Choose Language',
                    style: roboto(size: 18, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 20),
                  option(
                    Lang.ms,
                    'Bahasa Melayu',
                    'Teruskan dalam Bahasa Melayu',
                  ),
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
  const LoginScreen({super.key, this.embedded = false});
  final bool embedded;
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
      await context.read<Session>().signIn(
        _id.text,
        _pw.text,
        waitForAccess: false,
      );
      if (mounted && !widget.embedded) context.go('/home');
    } on AppException catch (e) {
      if (mounted) setState(() => _error = context.tr(e.code));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = topInset(context);
    final form = DecoratedBox(
      decoration: context.isLight
          ? const BoxDecoration()
          : brandStreak(context),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          19,
          widget.embedded ? 14 : top + 34,
          19,
          24,
        ),
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Brand(logo: 160),
              const SizedBox(height: 32),
              DarkField(
                controller: _id,
                hint: context.t('id_hint'),
                icon: Icons.phone_outlined,
                height: 56,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
              ),
              const SizedBox(height: 14),
              DarkField(
                controller: _pw,
                hint: context.t('password'),
                icon: Icons.lock,
                height: 56,
                obscure: _hide,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                autofillHints: const [AutofillHints.password],
                suffix: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: IconButton(
                    onPressed: () => setState(() => _hide = !_hide),
                    icon: Icon(
                      _hide
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: context.c.text,
                      size: 26,
                    ),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _ErrorBanner(text: _error!, onRetry: _submit),
              ],
              const SizedBox(height: 24),
              RedButton(
                label: context.t('login'),
                onPressed: _submit,
                loading: _busy,
                height: 56,
                radius: 16,
                fontSize: 18.5,
              ),
              const SizedBox(height: 14),
              TextButton(
                onPressed: () => context.push('/lupa'),
                style: TextButton.styleFrom(foregroundColor: context.c.text),
                child: Text(context.t('forgot'), style: roboto(size: 17)),
              ),
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      context.t('either_or'),
                      style: roboto(color: context.c.grey),
                    ),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: C.white,
                  foregroundColor: C.ink,
                  minimumSize: const Size(0, 52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _busy ? null : () => context.go('/kejohanan'),
                icon: const Icon(Icons.person_add),
                label: Text(
                  context.t('register_tournament'),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return widget.embedded ? form : Scaffold(body: form);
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
              style: TextButton.styleFrom(foregroundColor: context.c.text),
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
    if (_busy) return;
    if (_id.text.trim().isEmpty || _last4.text.trim().length != 4) {
      setState(() => _error = context.tr('not_verified'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = await context.read<Session>().repo.requestPasswordReset(
        _id.text,
        _last4.text,
      );
      if (!mounted) return;
      setState(() => _sentTo = email);
    } on AppException catch (e) {
      if (mounted) setState(() => _error = context.tr(e.code));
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
            const Icon(
              Icons.mark_email_read_outlined,
              color: C.green,
              size: 64,
            ),
            const SizedBox(height: 16),
            Text(
              context.t('link_sent', {'email': _sentTo!}),
              textAlign: TextAlign.center,
              style: roboto(size: 16),
            ),
            const SizedBox(height: 28),
            RedButton(
              label: context.t('done'),
              onPressed: () => context.go('/login'),
              height: 54,
            ),
          ] else ...[
            Text(
              context.t('reset_intro'),
              textAlign: TextAlign.center,
              style: roboto(
                size: 15,
                color: context.isLight ? context.c.grey : const Color(0xFFCFCFCF),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            DarkField(
              controller: _id,
              hint: context.t('id_hint'),
              icon: Icons.phone_outlined,
            ),
            const SizedBox(height: 12),
            DarkField(
              controller: _last4,
              hint: context.t('phone_last4'),
              icon: Icons.pin_outlined,
              keyboardType: TextInputType.number,
              maxLength: 4,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              _ErrorBanner(text: _error!, onRetry: _send),
            ],
            const SizedBox(height: 24),
            RedButton(
              label: context.t('send_link'),
              onPressed: _send,
              loading: _busy,
              height: 56,
              radius: 14,
            ),
            const SizedBox(height: 18),
            Text(
              context.t('reset_footnote'),
              textAlign: TextAlign.center,
              style: roboto(color: context.c.grey),
            ),
            TextButton.icon(
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go('/login'),
              icon: const Icon(Icons.chevron_left),
              label: Text(context.t('back_to_login')),
            ),
          ],
        ],
      ),
    );
  }
}

/// Sets a password from a recovery link or a signed-in club account.
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({super.key, this.recovery = true});
  final bool recovery;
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
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final session = context.read<Session>();
    try {
      await session.repo.updatePassword(_pw.text);
      if (!mounted) return;
      showSnack(context, context.tr('password_updated'));
      if (widget.recovery) {
        await session.recoveryDone();
        if (mounted && context.read<Session>().signedIn) context.go('/home');
      } else {
        context.pop();
      }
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
            const SizedBox(height: 24),
            RedButton(
              label: context.t('save_password'),
              onPressed: _save,
              loading: _busy,
              height: 56,
              radius: 14,
            ),
          ],
        ),
      ),
    );
  }
}
