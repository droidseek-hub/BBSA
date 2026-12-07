import 'dart:math';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/repository.dart';

/// Status bar height used when laying out against the reference (iPhone, 47).
double topInset(BuildContext context) => MediaQuery.paddingOf(context).top;

/// Image source: `asset:name` or a network URL.
class BbsaImage extends StatelessWidget {
  const BbsaImage(
    this.src, {
    super.key,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  final String? src;
  final BoxFit fit;
  final Alignment alignment;

  static String assetPath(String name) =>
      'assets/images/$name.${name == 'logo' ? 'png' : 'jpg'}';

  @override
  Widget build(BuildContext context) {
    final s = src;
    if (s == null || s.isEmpty) return Container(color: C.surface2);
    if (s.startsWith('asset:')) {
      return Image.asset(
        assetPath(s.substring(6)),
        fit: fit,
        alignment: alignment,
        filterQuality: FilterQuality.high,
      );
    }
    return Image.network(
      s,
      fit: fit,
      alignment: alignment,
      errorBuilder: (_, _, _) => Container(color: C.surface2),
    );
  }
}

/// Back arrow + centred title, as on every inner screen of the mockup.
/// [centerY] is the title's centre below the status bar.
class BbsaHeader extends StatelessWidget {
  const BbsaHeader({
    super.key,
    required this.title,
    this.onBack,
    this.centerY = 30,
    this.titleSize = 20,
  });

  final String title;
  final VoidCallback? onBack;
  final double centerY;
  final double titleSize;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: centerY * 2,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 56),
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: roboto(size: titleSize, weight: FontWeight.w600),
            ),
          ),
          PositionedDirectional(
            start: 4,
            child: IconButton(
              onPressed: onBack ?? () => _back(context),
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 21,
                color: C.white,
              ),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            ),
          ),
        ],
      ),
    );
  }

  static void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }
}

class RedButton extends StatelessWidget {
  const RedButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.height = 52,
    this.radius = 12,
    this.fontSize = 18,
    this.loading = false,
    this.width,
  });

  final String label;
  final VoidCallback? onPressed;
  final double height;
  final double radius;
  final double fontSize;
  final bool loading;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width ?? double.infinity,
      child: FilledButton(
        onPressed: loading ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: C.red,
          foregroundColor: C.white,
          disabledBackgroundColor: C.surface2,
          disabledForegroundColor: C.white,
          minimumSize: Size(0, max(height, Ui.target)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          textStyle: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
        child: loading
            ? SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: C.white,
                  semanticsLabel: label,
                ),
              )
            : Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}

/// Two pill tabs (Akan Datang / Telah Selesai, Lelaki / Wanita).
class PillTabs extends StatelessWidget {
  const PillTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.height = 52,
    this.gap = 9,
    this.fontSize = 17,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final double height;
  final double gap;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            child: Semantics(
              selected: i == index,
              button: true,
              child: Material(
                color: i == index ? C.red : C.surface2,
                borderRadius: BorderRadius.circular(height * 0.27),
                child: InkWell(
                  borderRadius: BorderRadius.circular(height * 0.27),
                  onTap: () => onChanged(i),
                  child: SizedBox(
                    height: height,
                    child: Center(
                      child: Text(
                        labels[i],
                        style: roboto(
                          size: fontSize,
                          weight: i == index
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Loads [future] and shows loading, error-with-retry and empty states.
class AsyncView<T> extends StatefulWidget {
  const AsyncView({
    super.key,
    required this.load,
    required this.builder,
    this.isEmpty,
    this.emptyKey = 'empty',
    this.placeholderFrame,
  });

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, VoidCallback reload)
  builder;
  final bool Function(T data)? isEmpty;
  final String emptyKey;
  final Widget Function(Widget body)? placeholderFrame;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _future = Future<T>.sync(widget.load);

  void _reload() {
    final next = Future<T>.sync(widget.load);
    setState(() {
      _future = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snap) {
        Widget placeholder(Widget body) =>
            widget.placeholderFrame?.call(body) ?? body;
        if (snap.connectionState != ConnectionState.done) {
          return placeholder(
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: CircularProgressIndicator(
                  semanticsLabel: context.t('loading'),
                ),
              ),
            ),
          );
        }
        if (snap.hasError) {
          final error = snap.error!;
          return placeholder(
            MessageView(
              icon: Icons.wifi_off_rounded,
              text: appErrorMessage(context, error),
              actionLabel: context.t('retry'),
              onAction: _reload,
            ),
          );
        }
        final data = snap.data as T;
        if (widget.isEmpty?.call(data) ?? false) {
          return placeholder(
            MessageView(
              icon: Icons.inbox_outlined,
              text: context.t(widget.emptyKey),
            ),
          );
        }
        return widget.builder(context, data, _reload);
      },
    );
  }
}

class MessageView extends StatelessWidget {
  const MessageView({
    super.key,
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
    this.color = C.grey,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: color),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: roboto(size: 15, color: C.white),
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: 20),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Dark rounded input used on the log-in and form screens.
class DarkField extends StatelessWidget {
  const DarkField({
    super.key,
    required this.controller,
    required this.hint,
    this.icon,
    this.obscure = false,
    this.suffix,
    this.keyboardType,
    this.height = 60,
    this.validator,
    this.forceErrorText,
    this.onChanged,
    this.textInputAction,
    this.onSubmitted,
    this.autofillHints,
    this.maxLength,
    this.persistentLabel = true,
    this.textCapitalization = TextCapitalization.none,
  });

  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final bool obscure;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final double height;
  final FormFieldValidator<String>? validator;
  final String? forceErrorText;
  final ValueChanged<String>? onChanged;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;
  final int? maxLength;
  final bool persistentLabel;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      validator: validator,
      forceErrorText: forceErrorText,
      onChanged: onChanged,
      textInputAction: textInputAction,
      onFieldSubmitted: onSubmitted,
      autofillHints: autofillHints,
      maxLength: maxLength,
      textCapitalization: textCapitalization,
      cursorColor: C.red,
      style: roboto(size: 18, weight: FontWeight.w500),
      decoration: InputDecoration(
        counterText: '',
        hintText: persistentLabel ? null : hint,
        labelText: persistentLabel ? hint : null,
        floatingLabelBehavior: persistentLabel
            ? FloatingLabelBehavior.always
            : null,
        floatingLabelStyle: persistentLabel
            ? roboto(size: 16, color: C.white)
            : null,
        hintStyle: roboto(size: 18, weight: FontWeight.w500, color: C.white),
        filled: true,
        fillColor: C.surface2,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          vertical: (height - 22) / 2,
          horizontal: 20,
        ),
        prefixIcon: icon == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 20, right: 14),
                child: Icon(icon, size: 25, color: C.white),
              ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: suffix,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: C.red, width: 1.2),
        ),
        errorStyle: roboto(size: 12.5, color: const Color(0xFFFF6B6B)),
        errorMaxLines: 4,
      ),
    );
  }
}

/// Plain scaffold for inner screens: black background, header, body.
class InnerScaffold extends StatelessWidget {
  const InnerScaffold({
    super.key,
    required this.title,
    required this.body,
    this.centerY = 30,
    this.background = C.black,
  });

  final String title;
  final Widget body;
  final double centerY;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: Column(
          children: [
            BbsaHeader(title: title, centerY: centerY),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class FormLayout extends StatelessWidget {
  const FormLayout({super.key, required this.fields, required this.actions});

  final Widget fields;
  final Widget actions;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(child: fields),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: actions,
      ),
    ],
  );
}

String appErrorMessage(BuildContext context, Object error) {
  final code = error is AppException ? error.code : 'error_generic';
  final message = context.tr(code);
  return message == code ? context.tr('error_generic') : message;
}

class BbsaTile extends StatelessWidget {
  const BbsaTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) => Material(
    color: C.surface,
    borderRadius: BorderRadius.circular(Ui.radius),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: Ui.pagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: C.redText),
                if (badge != null) ...[const Spacer(), badge!],
              ],
            ),
            const SizedBox(height: 8),
            Text(label, style: roboto(size: 15, weight: FontWeight.w500)),
          ],
        ),
      ),
    ),
  );
}

void showSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
