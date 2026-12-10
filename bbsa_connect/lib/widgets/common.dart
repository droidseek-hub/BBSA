import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import 'net_image.dart';
export 'net_image.dart';

/// Status bar height used when laying out against the reference (iPhone, 47).
double topInset(BuildContext context) => MediaQuery.paddingOf(context).top;

int imageCacheWidth(BuildContext context, double width) =>
    (width * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(1, 8192);

/// Image source: `asset:name` or a network URL.
class BbsaImage extends StatelessWidget {
  const BbsaImage(
    this.src, {
    super.key,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fallbackUrl,
  });

  final String? src;
  final BoxFit fit;
  final Alignment alignment;
  final String? fallbackUrl;

  static String assetPath(String name) =>
      'assets/images/$name.${name.startsWith('logo') ? 'png' : 'jpg'}';

  @override
  Widget build(BuildContext context) {
    final s = src;
    if (s == null || s.isEmpty) return Container(color: context.c.surface2);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final pixels = imageCacheWidth(context, width);
        if (s.startsWith('asset:')) {
          final name = s.substring(6);
          return Image.asset(
            assetPath(name == 'logo' && width <= 200 ? 'logo_small' : name),
            cacheWidth: pixels,
            fit: fit,
            alignment: alignment,
            filterQuality: FilterQuality.medium,
          );
        }
        return NetImage(
          s,
          fit: fit,
          alignment: alignment,
          fallbackUrl: fallbackUrl,
        );
      },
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
    this.titleSize = 22.5,
    this.action,
    this.showBack = true,
  });

  final String title;
  final VoidCallback? onBack;
  final double centerY;
  final double titleSize;
  final Widget? action;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height:
          centerY * 2 +
          (MediaQuery.textScalerOf(context).scale(titleSize) - titleSize).clamp(
            0,
            22,
          ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 50),
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: roboto(size: titleSize, weight: FontWeight.w700),
            ),
          ),
          if (action != null) Positioned(right: 4, child: action!),
          if (showBack)
            Positioned(
              left: 1,
              child: IconButton(
                onPressed: onBack ?? () => _back(context),
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 21,
                  color: context.c.text,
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
      height: height,
      width: width ?? double.infinity,
      child: Material(
        color: onPressed == null || loading
            ? C.red.withValues(alpha: 0.5)
            : C.red,
        borderRadius: BorderRadius.circular(radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: loading ? null : onPressed,
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: C.white,
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: roboto(
                        size: fontSize,
                        weight: FontWeight.w700,
                        color: C.white,
                      ),
                    ),
                  ),
          ),
        ),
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
                color: i == index ? C.red : context.c.surface2,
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
                          color: i == index ? C.white : context.c.text,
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

/// Loads data and shows loading, error-with-retry and empty states.
class AsyncView<T> extends StatefulWidget {
  const AsyncView({
    super.key,
    required this.load,
    required this.builder,
    this.isEmpty,
    this.emptyKey = 'empty',
    this.placeholderFrame,
    this.refreshable = false,
    this.beforeRefresh,
    this.skeleton = false,
  });

  final Future<T> Function() load;
  final Widget Function(
    BuildContext context,
    T data,
    Future<void> Function() reload,
  )
  builder;
  final bool Function(T data)? isEmpty;
  final String emptyKey;
  final Widget Function(Widget body)? placeholderFrame;
  final bool refreshable;
  final Future<void> Function()? beforeRefresh;
  final bool skeleton;

  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>>
    with WidgetsBindingObserver {
  late Future<T> _future = widget.load();
  GoRouter? _router;
  String? _location;
  bool _visible = true;
  bool _routeCurrent = true;
  bool _reloadScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = ModalRoute.of(context)?.settings is Page
        ? GoRouter.maybeOf(context)
        : null;
    if (_router != router) {
      _router?.routerDelegate.removeListener(_routeChanged);
      _router = router;
      _location = router == null
          ? null
          : GoRouterState.of(context).matchedLocation;
      _visible = router == null || router.state.matchedLocation == _location;
      router?.routerDelegate.addListener(_routeChanged);
    }
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current && !_routeCurrent) _scheduleReload();
    _routeCurrent = current;
  }

  void _routeChanged() {
    final visible = _router?.state.matchedLocation == _location;
    if (visible && !_visible) _scheduleReload();
    _visible = visible;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _visible && _routeCurrent) {
      _scheduleReload();
    }
  }

  void _scheduleReload() {
    if (_reloadScheduled) return;
    _reloadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reloadScheduled = false;
      if (mounted && _visible && _routeCurrent) _reload();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_routeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _reload() async {
    final next = widget.load();
    setState(() {
      _future = next;
    });
    try {
      await next;
    } catch (_) {
      // FutureBuilder displays the error.
    }
  }

  Future<void> _refresh() async {
    try {
      await widget.beforeRefresh?.call();
      if (!mounted) return;
      _reload();
      await _future;
    } catch (_) {
      // FutureBuilder shows the error and retry action.
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = FutureBuilder<T>(
      future: _future,
      builder: (context, snap) {
        Widget placeholder(Widget body) =>
            widget.placeholderFrame?.call(body) ??
            (widget.refreshable
                ? ListView(
                    physics: alwaysScrollablePhysics(context),
                    children: [body],
                  )
                : body);
        if (snap.connectionState != ConnectionState.done && !snap.hasData) {
          return placeholder(
            widget.skeleton || widget.refreshable
                ? const SkeletonCards()
                : const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(),
                    ),
                  ),
          );
        }
        if (snap.hasError) {
          final code = snap.error is AppException
              ? (snap.error as AppException).code
              : 'error_generic';
          final key = code == 'not_authorized' ? 'admin_only' : code;
          return placeholder(
            MessageView(
              icon: Icons.wifi_off_rounded,
              text: context.t(key),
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
    if (!widget.refreshable) return view;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context)
            .copyWith(physics: alwaysScrollablePhysics(context)),
        child: view,
      ),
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
    this.color,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: color ?? context.c.grey),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: roboto(size: 15, color: context.c.text),
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: 20),
              RedButton(
                label: actionLabel!,
                onPressed: onAction,
                width: 180,
                height: 46,
              ),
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
    this.persistentLabel = false,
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
            ? roboto(size: 16, color: context.c.text)
            : null,
        hintStyle: roboto(
          size: 18,
          weight: FontWeight.w500,
          color: context.c.grey,
        ),
        filled: true,
        fillColor: context.c.surface2,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          vertical: (height - 22) / 2,
          horizontal: 20,
        ),
        prefixIcon: icon == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 20, right: 14),
                child: Icon(icon, size: 25, color: context.c.text),
              ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: suffix,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: context.c.border),
        ),
        enabledBorder: context.isLight
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: context.c.border),
              )
            : null,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: C.red, width: 1.2),
        ),
        errorStyle: roboto(size: 12.5, color: context.errorTextColor),
        errorMaxLines: 4,
      ),
    );
  }
}

/// Common scaffold for pushed pages and shell branches.
class InnerScaffold extends StatelessWidget {
  const InnerScaffold({
    super.key,
    required this.title,
    required this.body,
    this.centerY = 30,
    this.background,
    this.showBrandStreak = false,
    this.action,
    this.showBack = true,
  });

  final String title;
  final Widget body;
  final double centerY;
  final Color? background;
  final bool showBrandStreak;
  final Widget? action;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion(
      value: context.systemBars,
      child: Scaffold(
        backgroundColor: background ?? context.c.bg,
        body: Column(
          children: [
            SizedBox(height: topInset(context)),
            if (showBrandStreak && context.isLight)
              const LightBrandStreak(child: SizedBox(height: 12)),
            BbsaHeader(
              title: title,
              centerY: centerY,
              action: action,
              showBack: showBack,
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

void showSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

ScrollPhysics alwaysScrollablePhysics(BuildContext context) =>
    AlwaysScrollableScrollPhysics(
      parent: ScrollConfiguration.of(context).getScrollPhysics(context),
    );

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.onTap,
    this.color,
    this.border,
  });
  final Widget child;
  final VoidCallback? onTap;
  final Color? color, border;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? context.c.surface,
    elevation: context.isLight ? 1.5 : 0,
    shadowColor: Colors.black26,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: BorderSide(color: border ?? context.c.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: onTap == null ? child : InkWell(onTap: onTap, child: child),
  );
}

class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(
      label,
      style: TextStyle(color: selected ? C.white : context.c.text),
    ),
    selected: selected,
    onSelected: (_) => onTap(),
    showCheckmark: false,
    selectedColor: C.red,
    backgroundColor: context.c.bg,
    side: BorderSide(color: selected ? C.red : context.c.border),
    shape: const StadiumBorder(),
  );
}

class SkeletonCards extends StatelessWidget {
  const SkeletonCards({super.key, this.count = 3});
  final int count;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      spacing: 10,
      children: [
        for (var i = 0; i < count; i++)
          const SurfaceCard(
            child: SizedBox(width: double.infinity, height: 92),
          ),
      ],
    ),
  );
}

/// Keeps the light-mode stripe inside a band reserved for graphics.
class LightBrandStreak extends StatelessWidget {
  const LightBrandStreak({super.key, required this.child, this.darkBand = false});

  final Widget child;
  final bool darkBand;

  @override
  Widget build(BuildContext context) {
    if (!context.isLight) return child;
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Colors.transparent],
              stops: [0.65, 1],
            ).createShader(bounds),
            child: DecoratedBox(
              decoration: brandStreak(context, darkBand: darkBand),
            ),
          ),
        ),
        SizedBox(width: double.infinity, child: Center(child: child)),
      ],
    );
  }
}

BoxDecoration brandStreak(BuildContext context, {bool darkBand = false}) =>
    BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: context.isLight && !darkBand
            ? const [
                Color(0xFFFBE5E6),
                Color(0xFFF6BEC1),
                C.red,
                Color(0xFFF5F6F8),
                Color(0xFFF5F6F8),
              ]
            : [
                const Color(0xFF3A1018),
                const Color(0xFF211118),
                context.isLight ? C.red : const Color(0xFF351019),
                AppColors.dark.bg,
                AppColors.dark.bg,
              ],
        stops: const [0, .32, .36, .39, 1],
      ),
    );

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: roboto(
      size: 13,
      weight: FontWeight.w800,
      color: color ?? context.c.grey,
    ),
  );
}

class AccessBanner extends StatelessWidget {
  const AccessBanner({super.key, required this.offline});
  final bool offline;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    child: Text(
      context.t(offline ? 'access_offline' : 'access_connecting'),
      textAlign: TextAlign.center,
      style: roboto(color: context.c.grey),
    ),
  );
}

class ThemeSetting extends StatelessWidget {
  const ThemeSetting({super.key});
  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    return ListTile(
      title: Text(context.t('theme')),
      trailing: DropdownButton<ThemeMode>(
        value: settings.themeMode,
        onChanged: (mode) {
          if (mode != null) settings.setThemeMode(mode);
        },
        items: [
          for (final mode in [
            ThemeMode.dark,
            ThemeMode.light,
            ThemeMode.system,
          ])
            DropdownMenuItem(
              value: mode,
              child: Text(context.t('theme_${mode.name}')),
            ),
        ],
      ),
    );
  }
}
