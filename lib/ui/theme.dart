import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design system: restrained dark glass, a cool accent, and spring-weighted
/// motion. Shared tokens keep surfaces and interactions consistent.

class AppColors {
  static const space = Color(0xFF090B10);
  static const surface = Color(0xFF131722);
  static const surfaceHi = Color(0xFF1B2230);
  static const glass = Color(0xC9141720);
  static const line = Color(0xFF2A3040);
  static const text = Color(0xFFE9EBEF);
  static const textDim = Color(0xFF9096A2);
  static const textFaint = Color(0xFF60666F);
  static const accent = Color(0xFFD8E2FF);
  static const accentAlt = Color(0xFFB5B5FF);
  static const danger = Color(0xFFE5857F);
}

class Motion {
  static const fast = Duration(milliseconds: 140);
  static const base = Duration(milliseconds: 260);
  static const slow = Duration(milliseconds: 420);
  static const out = Curves.easeOutCubic;
  static const spring = Curves.easeOutBack;
  static const inOut = Curves.easeInOutCubic;
  static const emphasized = Curves.easeInOutCubicEmphasized;
}

class AppText {
  /// Small caps-like technical text: labels in the galaxy, counters.
  static TextStyle mono({
    double size = 11,
    Color? color,
    double ls = .6,
    FontWeight w = FontWeight.w500,
  }) => GoogleFonts.jetBrainsMono(
    fontSize: size,
    letterSpacing: ls,
    fontWeight: w,
    color: color ?? AppColors.textDim,
  );
}

/// Fade plus a short rise. Used for every page.
class _FadeRiseTransitions extends PageTransitionsBuilder {
  const _FadeRiseTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Motion.out,
      reverseCurve: Curves.easeInCubic,
    );
    final slide = CurvedAnimation(
      parent: animation,
      curve: Motion.spring,
      reverseCurve: Curves.easeInCubic,
    );
    // "Reduce motion" in the system settings: only a fade, no movement.
    if (MediaQuery.of(context).disableAnimations)
      return FadeTransition(opacity: curved, child: child);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .035),
          end: Offset.zero,
        ).animate(slide),
        child: child,
      ),
    );
  }
}

class AppTheme {
  static ThemeData dark() {
    final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
    final text = GoogleFonts.onestTextTheme(
      base.textTheme,
    ).apply(bodyColor: AppColors.text, displayColor: AppColors.text);
    OutlineInputBorder border(Color c, [double w = .8]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(24),
      borderSide: BorderSide(color: c, width: w),
    );
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
    );
    return base.copyWith(
      scaffoldBackgroundColor: AppColors.space,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.accent,
        onPrimary: AppColors.space,
        secondary: AppColors.textDim,
        onSecondary: AppColors.space,
        surface: AppColors.surface,
        onSurface: AppColors.text,
        error: AppColors.danger,
        onError: AppColors.space,
        outline: AppColors.line,
      ),
      textTheme: text,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: const Color(0x0DFFFFFF),
      dividerTheme: const DividerThemeData(
        color: AppColors.line,
        thickness: .5,
        space: .5,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _FadeRiseTransitions(),
          TargetPlatform.iOS: _FadeRiseTransitions(),
          TargetPlatform.windows: _FadeRiseTransitions(),
          TargetPlatform.macOS: _FadeRiseTransitions(),
          TargetPlatform.linux: _FadeRiseTransitions(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: .1,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        isDense: true,
        hintStyle: const TextStyle(color: AppColors.textFaint),
        labelStyle: const TextStyle(color: AppColors.textDim),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 14,
        ),
        border: border(AppColors.line),
        enabledBorder: border(AppColors.line),
        focusedBorder: border(AppColors.textDim, 1),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: const BorderSide(color: AppColors.line, width: .8),
        backgroundColor: Colors.transparent,
        selectedColor: const Color(0x24FFFFFF),
        checkmarkColor: AppColors.accent,
        labelStyle: const TextStyle(fontSize: 12.5, color: AppColors.text),
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accent,
          foregroundColor: AppColors.space,
          shape: controlShape,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.text,
          shape: controlShape,
          side: const BorderSide(color: AppColors.line, width: .8),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.textDim,
          shape: controlShape,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: AppColors.text),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.space,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: CircleBorder(),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: AppColors.line, width: .8),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.surfaceHi,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.line, width: .8),
        ),
        textStyle: const TextStyle(fontSize: 14, color: AppColors.text),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surfaceHi,
        contentTextStyle: const TextStyle(color: AppColors.text),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.line, width: .8),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- widgets

/// Shrinks a little while pressed and returns with a soft spring.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.scale = .95,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
        child: AnimatedScale(
          scale: _down && !MediaQuery.of(context).disableAnimations
              ? widget.scale
              : 1,
          duration: _down ? Motion.fast : Motion.base,
          curve: _down ? Motion.out : Motion.spring,
          child: widget.child,
        ),
      ),
    );
  }
}

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.margin,
    this.padding,
    this.constraints,
    this.radius = 20,
    this.tint = AppColors.glass,
    this.blur = 18,
  });

  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;
  final double radius;
  final Color tint;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    return Container(
      margin: margin,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            constraints: constraints,
            padding: padding,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: borderRadius,
              border: Border.all(color: AppColors.line, width: .8),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: borderRadius,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

enum AppButtonStyle { filled, tonal, ghost }

/// Rounded button with a small lift on hover and a spring on release.
class AppButton extends StatefulWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.style = AppButtonStyle.tonal,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final AppButtonStyle style;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final filled = widget.style == AppButtonStyle.filled;
    final ghost = widget.style == AppButtonStyle.ghost;
    final enabled = widget.onTap != null;
    final fg = filled
        ? AppColors.space
        : (ghost ? AppColors.textDim : AppColors.text);
    final bg = filled
        ? (_hover ? Colors.white : AppColors.accent)
        : ghost
        ? (_hover ? const Color(0x14FFFFFF) : Colors.transparent)
        : (_hover ? const Color(0x24FFFFFF) : const Color(0x14FFFFFF));
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Pressable(
        onTap: widget.onTap,
        child: Opacity(
          opacity: enabled ? 1 : .48,
          child: AnimatedContainer(
            duration: Motion.fast,
            curve: Motion.out,
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: filled ? null : bg,
              gradient: filled
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [AppColors.accent, AppColors.accentAlt],
                    )
                  : null,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: filled || ghost ? Colors.transparent : AppColors.line,
                width: .8,
              ),
              boxShadow: filled && _hover
                  ? [
                      BoxShadow(
                        color: AppColors.accentAlt.withValues(alpha: .22),
                        blurRadius: 16,
                        offset: const Offset(0, 5),
                      ),
                    ]
                  : const [],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, size: 18, color: fg),
                  const SizedBox(width: 8),
                ],
                Text(
                  widget.label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: .1,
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

/// Round glass button with a single icon.
class AppIconButton extends StatefulWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool active;

  @override
  State<AppIconButton> createState() => _AppIconButtonState();
}

class _AppIconButtonState extends State<AppIconButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final w = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Pressable(
        onTap: widget.onTap,
        scale: .9,
        child: AnimatedContainer(
          duration: Motion.fast,
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.active
                ? AppColors.accent
                : (_hover ? const Color(0x24FFFFFF) : const Color(0x14FFFFFF)),
            border: Border.all(color: AppColors.line, width: .8),
          ),
          child: AnimatedRotation(
            turns: widget.active ? .125 : 0,
            duration: Motion.base,
            curve: Motion.spring,
            child: Icon(
              widget.icon,
              size: 20,
              color: widget.active ? AppColors.space : AppColors.text,
            ),
          ),
        ),
      ),
    );
    return widget.tooltip == null
        ? w
        : Tooltip(message: widget.tooltip!, child: w);
  }
}

/// Small pill for classes and search results.
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    required this.onTap,
    this.dim = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: ShapeDecoration(
          color: const Color(0x0FFFFFFF),
          shape: const StadiumBorder(
            side: BorderSide(color: AppColors.line, width: .8),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            color: dim ? AppColors.textDim : AppColors.text,
          ),
        ),
      ),
    );
  }
}

/// Fades in and rises a little, optionally after a delay (for staggering).
class Reveal extends StatefulWidget {
  const Reveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.dy = 10,
  });

  final Widget child;
  final Duration delay;
  final double dy;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.slow,
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return widget.child;
    final a = CurvedAnimation(parent: _c, curve: Motion.out);
    final spring = CurvedAnimation(parent: _c, curve: Motion.spring);
    return AnimatedBuilder(
      animation: Listenable.merge([a, spring]),
      builder: (_, child) => Opacity(
        opacity: a.value,
        child: Transform.translate(
          offset: Offset(0, (1 - spring.value) * widget.dy),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}
