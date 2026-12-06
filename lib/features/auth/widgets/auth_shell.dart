import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/i18n/language_switcher.dart';
import 'watch_demo_player.dart';

// ═══════════════════════════════════════════════════════════════════════════
// 1. DESIGN TOKENS & TYPOGRAPHY (Lighter Smooth Blur, No Strokes, Soft Shadow)
// ═══════════════════════════════════════════════════════════════════════════

class AuthTheme {
  AuthTheme._();

  static const String bgAsset = 'assets/images/auth_bg.png';
  static const String logoAsset = 'assets/images/r_logo.png';

  static const Color obsidian = Color(0xFF060406);

  // Lighter, airier glass blur surfaces (not overly dark)
  static const Color glassPanel = Color(0x68A777E);
  static const Color glassInput = Color(0x4D2A161E);
  static const Color glassInputHover = Color(0x61361C27);
  static const Color glassInputFocused = Color(0x73422230);
  static const Color glassPill = Color(0x3B1D0E14);

  static const Color crimson = Color(0xFFD9163B);
  static const Color crimsonDeep = Color(0xFF8C0922);
  static const Color crimsonGlow = Color(0xFFFF2A54);
  static const Color crimsonSoft = Color(0xFFFF758F);

  static const Color textPrimary = Color(0xFFF7F4F5);
  static const Color textSecondary = Color(0xFFD4C9CE);
  static const Color textMuted = Color(0xFFA6999F);

  static const LinearGradient ctaGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFFE81941), Color(0xFF9E0B27)],
  );

  static const LinearGradient ctaHoverGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFFFF2650), Color(0xFFB80E2E)],
  );

  static const LinearGradient heroAccentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFF2E58), Color(0xFFC21032)],
  );

  static TextStyle display(
      double size, {
        Color color = textPrimary,
        FontWeight weight = FontWeight.w700,
        double height = 1.06,
      }) {
    return GoogleFonts.plusJakartaSans(
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: -size * 0.025,
      color: color,
    );
  }

  static TextStyle body(
      double size, {
        Color color = textSecondary,
        FontWeight weight = FontWeight.w400,
        double height = 1.45,
      }) {
    return GoogleFonts.inter(
      fontSize: size,
      fontWeight: weight,
      height: height,
      color: color,
    );
  }

  static TextStyle mono(
      double size, {
        Color color = textPrimary,
        FontWeight weight = FontWeight.w600,
      }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: size,
      fontWeight: weight,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static TextStyle label(
      double size, {
        Color color = textMuted,
        FontWeight weight = FontWeight.w600,
      }) {
    return GoogleFonts.inter(
      fontSize: size,
      fontWeight: weight,
      letterSpacing: 0.8,
      color: color,
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 1B. BUSINESS CONTACT DETAILS (single place to edit)
// ═══════════════════════════════════════════════════════════════════════════

class AuthContact {
  AuthContact._();

  static const String email = 'revline.console@gmail.com';
  static const String phone = '+201153170159';
  static const String address =
      'Northern Expansions, Creek Park Compound, 6 October City, Egypt';
  static const String copyright = '© 2026 Revline. All rights reserved.';
}

// ═══════════════════════════════════════════════════════════════════════════
// 2. ASSET HELPERS (Clean Background Scale + Center-Cropped r_logo)
// ═══════════════════════════════════════════════════════════════════════════

class _SafeAssetImage extends StatelessWidget {
  const _SafeAssetImage({
    required this.assetPath,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.width,
    this.height,
    this.fallback,
  });

  final String assetPath;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final double? width;
  final double? height;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetPath,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => fallback ?? const SizedBox.shrink(),
    );
  }
}

class RevlineBrandLogo extends StatelessWidget {
  const RevlineBrandLogo({
    super.key,
    this.size = 44,
    this.imageScale = 1.24,
  });

  final double size;
  final double imageScale;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.28;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF1A0910),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.28),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Transform.scale(
        scale: imageScale,
        alignment: Alignment.center,
        child: _SafeAssetImage(
          assetPath: AuthTheme.logoAsset,
          fit: BoxFit.cover,
          alignment: Alignment.center,
          fallback: Center(
            child: Text(
              'R',
              style: AuthTheme.display(
                size * 0.54,
                color: AuthTheme.crimsonGlow,
                weight: FontWeight.w800,
                height: 1.0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 3. MOTION, BADGES & BANNERS
// ═══════════════════════════════════════════════════════════════════════════

class AuthReveal extends StatefulWidget {
  const AuthReveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = const Offset(0, 8),
    this.duration = const Duration(milliseconds: 340),
  });

  final Widget child;
  final Duration delay;
  final Offset offset;
  final Duration duration;

  @override
  State<AuthReveal> createState() => _AuthRevealState();
}

class _AuthRevealState extends State<AuthReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(begin: widget.offset, end: Offset.zero)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));

    if (widget.delay == Duration.zero) {
      _ctrl.forward();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

class AuthGradientText extends StatelessWidget {
  const AuthGradientText(
      this.text, {
        super.key,
        required this.style,
        this.gradient = AuthTheme.heroAccentGradient,
      });

  final String text;
  final TextStyle style;
  final Gradient gradient;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) =>
          gradient.createShader(Rect.fromLTWH(0, 0, bounds.width, bounds.height)),
      child: Text(text, style: style.copyWith(color: Colors.white)),
    );
  }
}

class AuthBadge extends StatelessWidget {
  const AuthBadge(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.18),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
            color: AuthTheme.glassPill,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: AuthTheme.crimsonGlow,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: AuthTheme.body(
                    11.5,
                    color: AuthTheme.textPrimary,
                    weight: FontWeight.w500,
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

class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner({super.key, this.message});
  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null || message!.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.18),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              color: AuthTheme.crimson.withOpacity(0.24),
              child: Row(
                children: [
                  const Icon(
                    CupertinoIcons.exclamationmark_circle_fill,
                    size: 14,
                    color: AuthTheme.crimsonSoft,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      message!,
                      style: AuthTheme.body(
                        11.5,
                        color: const Color(0xFFFFC2CD),
                        weight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 4. INTERACTIVE INPUTS (Stroke-Free Glass Blur + Soft Back Shadow) & BUTTONS
// ═══════════════════════════════════════════════════════════════════════════

class AuthTextLink extends StatefulWidget {
  const AuthTextLink({
    super.key,
    required this.label,
    required this.onTap,
    this.color = AuthTheme.crimsonGlow,
    this.size = 11.5,
  });

  final String label;
  final VoidCallback? onTap;
  final Color color;
  final double size;

  @override
  State<AuthTextLink> createState() => _AuthTextLinkState();
}

class _AuthTextLinkState extends State<AuthTextLink> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(
            widget.label,
            style: AuthTheme.body(
              widget.size,
              color: !enabled
                  ? AuthTheme.textMuted
                  : (_hover ? Colors.white : widget.color),
              weight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class AuthField extends StatefulWidget {
  const AuthField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.keyboardType,
    this.obscure = false,
    this.onSubmitted,
    this.onChanged,
    this.inputFormatters,
    this.textInputAction,
    this.autofillHints,
    this.enabled = true,
    this.hasError = false,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final TextInputType? keyboardType;
  final bool obscure;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final bool enabled;
  final bool hasError;

  @override
  State<AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<AuthField> {
  final FocusNode _focus = FocusNode();
  bool _hover = false;
  bool _reveal = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;
    final fillColor = focused
        ? AuthTheme.glassInputFocused
        : (_hover ? AuthTheme.glassInputHover : AuthTheme.glassInput);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, bottom: 5),
          child: Text(
            widget.label,
            style: AuthTheme.body(
              11.5,
              color: focused ? AuthTheme.textPrimary : AuthTheme.textSecondary,
              weight: FontWeight.w500,
            ),
          ),
        ),
        MouseRegion(
          cursor: SystemMouseCursors.text,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(focused ? 0.24 : 0.16),
                  blurRadius: focused ? 14 : 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 45,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  color: fillColor,
                  child: Row(
                    children: [
                      Icon(
                        widget.icon,
                        size: 15,
                        color: focused ? AuthTheme.crimsonSoft : AuthTheme.textSecondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: widget.controller,
                          focusNode: _focus,
                          enabled: widget.enabled,
                          obscureText: widget.obscure && !_reveal,
                          keyboardType: widget.keyboardType,
                          textInputAction: widget.textInputAction,
                          inputFormatters: widget.inputFormatters,
                          autofillHints: widget.autofillHints,
                          onSubmitted: widget.onSubmitted,
                          onChanged: widget.onChanged,
                          cursorColor: AuthTheme.crimsonGlow,
                          style: AuthTheme.body(
                            12.5,
                            color: AuthTheme.textPrimary,
                            weight: FontWeight.w500,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            isCollapsed: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            errorBorder: InputBorder.none,
                            focusedErrorBorder: InputBorder.none,
                            hintText: tr(widget.hint),
                            hintStyle: AuthTheme.body(
                              12,
                              color: AuthTheme.textMuted,
                              weight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                      if (widget.obscure)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _reveal = !_reveal),
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(start: 8),
                            child: Icon(
                              _reveal
                                  ? CupertinoIcons.eye_slash
                                  : CupertinoIcons.eye,
                              size: 15,
                              color: AuthTheme.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class AuthButton extends StatefulWidget {
  const AuthButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.ghost = false,
    this.dense = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool loading;
  final bool expand;
  final bool ghost;
  final bool dense;

  @override
  State<AuthButton> createState() => _AuthButtonState();
}

class _AuthButtonState extends State<AuthButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null && !widget.loading;
    final hovered = _hover && enabled;
    final height = widget.dense ? 38.0 : 45.0;

    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: widget.dense ? 16 : 22),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: AuthTheme.body(
                widget.dense ? 11.5 : 12.5,
                color: Colors.white,
                weight: FontWeight.w600,
              ),
            ),
          ),
          if (widget.loading) ...[
            const SizedBox(width: 8),
            const SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
          ] else if (widget.icon != null) ...[
            const SizedBox(width: 7),
            Icon(
              widget.icon,
              size: widget.dense ? 13 : 14,
              color: Colors.white,
            ),
          ],
        ],
      ),
    );

    final Widget styledButton = widget.ghost
        ? Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.16),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            height: height,
            color: Colors.white.withOpacity(hovered ? 0.16 : 0.08),
            child: content,
          ),
        ),
      ),
    )
        : Container(
      height: height,
      decoration: BoxDecoration(
        gradient:
        hovered ? AuthTheme.ctaHoverGradient : AuthTheme.ctaGradient,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: AuthTheme.crimson.withOpacity(hovered ? 0.38 : 0.24),
            blurRadius: hovered ? 18 : 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: content,
    );

    final button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: enabled ? widget.onTap : null,
        child: Opacity(
          opacity: widget.onTap == null ? 0.45 : 1.0,
          child: styledButton,
        ),
      ),
    );

    return widget.expand
        ? SizedBox(width: double.infinity, child: button)
        : button;
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 5. AUTH SHELL (Independent Top-Anchored Hero + Slimmer Lighter Blur Card)
// ═══════════════════════════════════════════════════════════════════════════

class AuthShell extends StatefulWidget {
  const AuthShell({
    super.key,
    required this.children,
    required this.footer,
    this.quote = 'We replaced three messy tools and a WhatsApp group with one panel.',
    this.author = 'Fahd Ehab · Revline',
    this.cardTitle = 'Welcome back',
    this.cardSubtitle = 'Sign in to your account to continue',
    this.demoStart = WatchDemoStart.registration,
  });

  final Widget children;
  final Widget footer;
  final String quote;
  final String author;
  final String cardTitle;
  final String cardSubtitle;

  /// Chapter the "Watch Demo" video starts at on this page.
  final WatchDemoStart demoStart;

  @override
  State<AuthShell> createState() => _AuthShellState();
}

class _AuthShellState extends State<AuthShell> {
  bool _plansOpen = false;

  void _openDemo() => showWatchDemo(context, start: widget.demoStart);

  void _togglePlans() => setState(() => _plansOpen = !_plansOpen);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isDesktop = size.width >= 960;
    final hPad = isDesktop ? 44.0 : 18.0;

    return Scaffold(
      backgroundColor: AuthTheme.obsidian,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Clean, unstretched background image (no added color/gradient/light)
          Positioned.fill(
            child: RtlMirror(child: _SafeAssetImage(
              assetPath: AuthTheme.bgAsset,
              fit: BoxFit.cover,
              alignment: Alignment.center,
              fallback: const ColoredBox(color: AuthTheme.obsidian),
            )),
          ),

          SafeArea(
            child: Column(
              children: [
                _buildTopBar(context, isDesktop),
                Expanded(
                  child: CustomScrollView(
                    physics: const BouncingScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          hPad,
                          isDesktop ? 10 : 8,
                          hPad,
                          0,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1220),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  isDesktop
                                      ? Row(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 13,
                                        child: Padding(
                                          padding:
                                          const EdgeInsetsDirectional.only(
                                            top: 12,
                                            end: 36,
                                          ),
                                          child: _buildHeroColumn(context),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 372,
                                        child: _buildGlassyCard(context),
                                      ),
                                    ],
                                  )
                                      : Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.stretch,
                                    children: [
                                      _buildHeroColumn(context),
                                      const SizedBox(height: 22),
                                      _buildGlassyCard(context),
                                    ],
                                  ),
                                  const SizedBox(height: 32),
                                  _PlansSection(
                                    open: _plansOpen,
                                    onToggle: _togglePlans,
                                    isDesktop: isDesktop,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Footer is pinned to the bottom on short pages and
                      // flows after the content (incl. plans) on long pages.
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(hPad, 32, hPad, 18),
                            child: ConstrainedBox(
                              constraints:
                              const BoxConstraints(maxWidth: 1220),
                              child: _ContactFooter(isDesktop: isDesktop),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, bool isDesktop) {
    final narrow = MediaQuery.sizeOf(context).width < 520;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 44 : 18,
        vertical: 12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (narrow)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Center(child: LanguagePill(compact: true)),
            ),
          _buildTopBarRow(context, isDesktop, narrow),
        ],
      ),
    );
  }

  Widget _buildTopBarRow(BuildContext context, bool isDesktop, bool narrow) {
    return Row(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => context.go('/'),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const RevlineBrandLogo(size: 40, imageScale: 1.25),
              const SizedBox(width: 11),
              Text(
                'Revline',
                style: AuthTheme.display(
                  18,
                  weight: FontWeight.w700,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        if (!narrow) ...[
          const LanguagePill(),
          const SizedBox(width: 12),
        ],
        GestureDetector(
          onTap: () => context.go('/register'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              gradient: AuthTheme.ctaGradient,
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: AuthTheme.crimson.withOpacity(0.24),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Get Started',
                  style: AuthTheme.body(
                    12,
                    color: Colors.white,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  CupertinoIcons.arrow_right,
                  size: 13,
                  color: Colors.white,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeroColumn(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const AuthBadge('Workshop operations suite'),
        const SizedBox(height: 12),
        Text(
          'Smarter Garage',
          style: AuthTheme.display(
            54,
            color: AuthTheme.textPrimary,
            weight: FontWeight.w800,
            height: 1.03,
          ),
        ),
        AuthGradientText(
          'Management',
          style: AuthTheme.display(
            54,
            weight: FontWeight.w800,
            height: 1.03,
          ),
        ),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(
            'Manage your auto repair center with ease. Book appointments, track services and grow your business.',
            style: AuthTheme.body(
              13.5,
              color: AuthTheme.textSecondary,
              height: 1.5,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: const [
            _SmoothBlurPill(
              icon: CupertinoIcons.calendar,
              title: 'Online',
              subtitle: 'Appointments',
            ),
            _SmoothBlurPill(
              icon: CupertinoIcons.wrench_fill,
              title: 'Workshop',
              subtitle: 'Management',
            ),
            _SmoothBlurPill(
              icon: CupertinoIcons.chart_bar_alt_fill,
              title: 'Business',
              subtitle: 'Analytics',
            ),
          ],
        ),
        const SizedBox(height: 22),
        Wrap(
          spacing: 14,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AuthButton(
              label: 'Get Started Free',
              icon: CupertinoIcons.arrow_right,
              onTap: () => context.go('/register'),
            ),
            _WatchDemoButton(onTap: _openDemo),
          ],
        ),
      ],
    );
  }

  Widget _buildGlassyCard(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.25),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(22, 34, 22, 32),
            color: AuthTheme.glassPanel,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const RevlineBrandLogo(size: 50, imageScale: 1.28),
                    const SizedBox(height: 12),
                    Text(
                      widget.cardTitle,
                      textAlign: TextAlign.center,
                      style: AuthTheme.display(
                        19,
                        weight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.cardSubtitle,
                      textAlign: TextAlign.center,
                      style: AuthTheme.body(
                        11.5,
                        color: AuthTheme.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 36), // Logo/başlık ile form arası boşluğu açar
                widget.children,
                const SizedBox(height: 28),
                widget.footer,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SmoothBlurPill extends StatelessWidget {
  const _SmoothBlurPill({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.16),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            width: 124,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            color: AuthTheme.glassPill,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: AuthTheme.crimsonGlow),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AuthTheme.body(
                    11.5,
                    color: AuthTheme.textPrimary,
                    weight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AuthTheme.body(
                    11,
                    color: AuthTheme.textSecondary,
                    weight: FontWeight.w400,
                    height: 1.25,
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

class _WatchDemoButton extends StatefulWidget {
  const _WatchDemoButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_WatchDemoButton> createState() => _WatchDemoButtonState();
}

class _WatchDemoButtonState extends State<_WatchDemoButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.18),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                height: 45,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                color: Colors.white.withOpacity(_hover ? 0.14 : 0.08),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withOpacity(0.45),
                          width: 1.2,
                        ),
                      ),
                      child: const Icon(
                        CupertinoIcons.play_fill,
                        size: 10,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      'Watch Demo',
                      style: AuthTheme.body(
                        12.5,
                        color: AuthTheme.textPrimary,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 6. SUBSCRIPTION PLANS (Expandable Glass Section)
// ═══════════════════════════════════════════════════════════════════════════

class _PlanData {
  const _PlanData({
    required this.index,
    required this.name,
    required this.monthly,
    required this.yearly,
    required this.features,
    required this.ctaLabel,
    this.badge,
    this.highlighted = false,
  });

  final String index;
  final String name;
  final String monthly;
  final String yearly;
  final List<String> features;
  final String ctaLabel;
  final String? badge;
  final bool highlighted;
}

const List<_PlanData> _kPlans = [
  _PlanData(
    index: '01',
    name: 'The Standard',
    monthly: '2,000',
    yearly: '20,000',
    features: [
      '1 branch',
      'Unlimited customers',
      'Up to 3 staff seats',
      'Basic custom appearance (logo)',
      'Standard reports & exports',
      'Email support · 48h response',
    ],
    ctaLabel: 'Start 3-day trial',
  ),
  _PlanData(
    index: '02',
    name: 'The Premium',
    monthly: '3,500',
    yearly: '35,000',
    features: [
      'Everything in Standard',
      'Up to 2 branches',
      'Unlimited customers',
      'Full custom appearance (logo, colors)',
      'Priority support · 24h response',
    ],
    ctaLabel: 'Subscribe to Premium',
    badge: 'MOST CHOSEN',
    highlighted: true,
  ),
  _PlanData(
    index: '03',
    name: 'The Enterprise',
    monthly: '5,000',
    yearly: '50,000',
    features: [
      'Everything in Premium',
      'Up to 4 branches',
      'Advanced reports & analytics',
      'Priority feature requests',
      'Quarterly business review',
    ],
    ctaLabel: 'Subscribe to Enterprise',
  ),
];

class _PlansSection extends StatefulWidget {
  const _PlansSection({
    required this.open,
    required this.onToggle,
    required this.isDesktop,
  });

  final bool open;
  final VoidCallback onToggle;
  final bool isDesktop;

  @override
  State<_PlansSection> createState() => _PlansSectionState();
}

class _PlansSectionState extends State<_PlansSection> {
  bool _hover = false;

  void _goRegister() => context.go('/register');

  Widget _buildPlans(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final sideBySide = width >= 960;

    if (sideBySide) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _kPlans.length; i++) ...[
              if (i > 0) const SizedBox(width: 16),
              Expanded(
                child: _PlanCard(
                  plan: _kPlans[i],
                  fill: true,
                  onTap: _goRegister,
                ),
              ),
            ],
          ],
        ),
      );
    }

    // Tablet & mobile: stacked, centered, comfortable reading width.
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _kPlans.length; i++) ...[
              if (i > 0) const SizedBox(height: 14),
              _PlanCard(
                plan: _kPlans[i],
                fill: false,
                onTap: _goRegister,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = widget.open;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Container(
            width: double.infinity,
            color: AuthTheme.glassPill,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── Trigger ──────────────────────────────────────────────
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => setState(() => _hover = true),
                  onExit: (_) => setState(() => _hover = false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onToggle,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      color: Colors.white.withOpacity(_hover ? 0.05 : 0.0),
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.isDesktop ? 28 : 18,
                        vertical: 18,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              gradient: AuthTheme.ctaGradient,
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: AuthTheme.crimson.withOpacity(0.24),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Icon(
                              CupertinoIcons.square_stack_3d_up_fill,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  open ? 'Hide Plans' : 'Show Plans',
                                  style: AuthTheme.display(
                                    17,
                                    weight: FontWeight.w700,
                                    height: 1.15,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Subscription plans · monthly prices in EGP',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AuthTheme.body(
                                    11.5,
                                    color: AuthTheme.textSecondary,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          AnimatedRotation(
                            turns: open ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeOutCubic,
                            child: const Icon(
                              CupertinoIcons.chevron_down,
                              size: 16,
                              color: AuthTheme.crimsonSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // ── Expandable content ───────────────────────────────────
                AnimatedSize(
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: open
                      ? AuthReveal(
                    key: const ValueKey('plans-open'),
                    offset: const Offset(0, 10),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        widget.isDesktop ? 28 : 16,
                        4,
                        widget.isDesktop ? 28 : 16,
                        widget.isDesktop ? 28 : 18,
                      ),
                      child: _buildPlans(context),
                    ),
                  )
                      : const SizedBox(
                    key: ValueKey('plans-closed'),
                    width: double.infinity,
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

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.fill,
    required this.onTap,
  });

  final _PlanData plan;
  final bool fill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final highlighted = plan.highlighted;

    final features = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final f in plan.features)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    CupertinoIcons.checkmark_circle_fill,
                    size: 14,
                    color: AuthTheme.crimsonGlow,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    f,
                    style: AuthTheme.body(
                      12,
                      color: AuthTheme.textPrimary,
                      weight: FontWeight.w400,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: highlighted
                ? AuthTheme.crimson.withOpacity(0.22)
                : Colors.black.withOpacity(0.18),
            blurRadius: highlighted ? 22 : 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            color: highlighted
                ? AuthTheme.crimson.withOpacity(0.20)
                : Colors.white.withOpacity(0.06),
            child: Column(
              mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Index + badge
                Row(
                  children: [
                    Text(
                      plan.index,
                      style: AuthTheme.mono(
                        11.5,
                        color: highlighted
                            ? AuthTheme.crimsonSoft
                            : AuthTheme.textMuted,
                      ),
                    ),
                    const Spacer(),
                    if (plan.badge != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          gradient: AuthTheme.ctaGradient,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          plan.badge!,
                          style: AuthTheme.label(
                            9.5,
                            color: Colors.white,
                            weight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  plan.name,
                  style: AuthTheme.display(
                    20,
                    weight: FontWeight.w700,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 14),

                // Price
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      'EGP',
                      style: AuthTheme.body(
                        12.5,
                        color: AuthTheme.textSecondary,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        plan.monthly,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AuthTheme.display(
                          36,
                          weight: FontWeight.w800,
                          height: 1.0,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '/ month',
                      style: AuthTheme.body(
                        12,
                        color: AuthTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'or ${plan.yearly} / year',
                  style: AuthTheme.body(
                    11.5,
                    color: AuthTheme.textMuted,
                    weight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 16),
                Container(height: 1, color: Colors.white.withOpacity(0.08)),
                const SizedBox(height: 16),

                if (fill) Expanded(child: features) else features,

                const SizedBox(height: 10),
                AuthButton(
                  label: plan.ctaLabel,
                  icon: CupertinoIcons.arrow_right,
                  expand: true,
                  ghost: !highlighted,
                  onTap: onTap,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 7. PERMANENT BUSINESS CONTACT FOOTER
// ═══════════════════════════════════════════════════════════════════════════

class _ContactFooter extends StatelessWidget {
  const _ContactFooter({required this.isDesktop});

  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    const items = [
      _ContactItem(
        icon: CupertinoIcons.mail_solid,
        title: 'Business Email',
        value: AuthContact.email,
      ),
      _ContactItem(
        icon: CupertinoIcons.phone_fill,
        title: 'Business Phone',
        value: AuthContact.phone,
      ),
      _ContactItem(
        icon: CupertinoIcons.location_solid,
        title: 'Business Address',
        value: AuthContact.address,
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.18),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: isDesktop ? 28 : 18,
              vertical: 20,
            ),
            color: AuthTheme.glassPill,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isDesktop)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 10, child: items[0]),
                      const SizedBox(width: 20),
                      Expanded(flex: 8, child: items[1]),
                      const SizedBox(width: 20),
                      Expanded(flex: 14, child: items[2]),
                    ],
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(height: 14),
                        items[i],
                      ],
                    ],
                  ),
                const SizedBox(height: 16),
                Container(height: 1, color: Colors.white.withOpacity(0.08)),
                const SizedBox(height: 12),
                Text(
                  AuthContact.copyright,
                  textAlign: isDesktop ? TextAlign.start : TextAlign.center,
                  style: AuthTheme.body(
                    11,
                    color: AuthTheme.textMuted,
                    weight: FontWeight.w400,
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

class _ContactItem extends StatelessWidget {
  const _ContactItem({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.08),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 14, color: AuthTheme.crimsonGlow),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: AuthTheme.body(
                  11,
                  color: AuthTheme.textMuted,
                  weight: FontWeight.w500,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 3),
              SelectableText(
                value,
                style: AuthTheme.body(
                  12.5,
                  color: AuthTheme.textPrimary,
                  weight: FontWeight.w500,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}