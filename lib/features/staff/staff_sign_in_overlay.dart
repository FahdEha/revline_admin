// lib/features/staff/staff_sign_in_overlay.dart
//
// Sahip oturumu içinde tam ekran, bulanık "kullanıcı değiştir" katmanı.
//   Staff (varsayılan): e-posta + şifre → Firebase Auth (ikincil örnek) → uid bu merkezin aktif
//                       personel hesabına bağlı olmalı → personel modu (yalnızca verilen izinler).
//   Owner:              yalnızca şifre → oturumdaki sahip hesabının e-postasıyla Firebase Auth'ta
//                       doğrulanır → sahip modu.
//   Manager:            Mevcut sistemde ayrı bir yönetici kimliği yok; uydurulmadı. Seçenek
//                       görünür ama devre dışıdır (bkz. STAFF_ACCESS_NOTES.md).
// Veritabanında şifre karşılaştırması yapılmaz.

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/finance_models.dart';
import '../../providers/finance_providers.dart';
import '../../shared/widgets/brand_mark.dart';
import '../../shared/widgets/rv_kit.dart';
import '../../shared/widgets/toast.dart';

class StaffSignInOverlay extends ConsumerStatefulWidget {
  const StaffSignInOverlay({super.key, required this.forced, required this.location});

  /// Geçerli sayfa; giriş sonrası yeni kullanıcı bu sayfayı açamıyorsa izinli ilk sayfaya gidilir.
  final String location;

  /// true → oturum kilitli (geçersiz personel oturumu); kapatılamaz, giriş şart.
  final bool forced;
  @override
  ConsumerState<StaffSignInOverlay> createState() => _StaffSignInOverlayState();
}

class _StaffSignInOverlayState extends ConsumerState<StaffSignInOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 420))..forward();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _passFocus = FocusNode();
  String _role = 'staff';
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _in.dispose();
    _email.dispose();
    _pass.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    await _in.reverse();
    if (mounted) ref.read(staffSignInOpenProvider.notifier).state = false;
  }

  Future<void> _submit() async {
    if (_busy) return;
    final email = _email.text.trim();
    final pass = _pass.text;
    if (_role == 'staff' && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (pass.isEmpty) {
      setState(() => _error = 'Enter your password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = ref.read(staffAuthProvider);
      String who;
      if (_role == 'owner') {
        await auth.signInOwner(pass);
        who = tr('Owner');
      } else {
        final s = await auth.signInStaff(email, pass);
        who = s.name;
      }
      _pass.clear();
      if (!mounted) return;
      await _in.reverse();
      if (!mounted) return;
      ref.read(staffSignInOpenProvider.notifier).state = false;
      // Yeni kullanıcının erişemeyeceği bir sayfada kalınmasın.
      final scope = ref.read(accessScopeProvider);
      final loc = widget.location;
      if (!scope.canRoute(loc)) {
        final first = scope.firstAllowedRoute();
        if (first != null) GoRouter.of(context).go(first);
      }
      Toast.show(context, title: tr('Signed in'), message: who, tone: StatusTone.positive);
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final emailVisible = _role == 'staff';
    final manager = _role == 'manager';
    return AnimatedBuilder(
      animation: _in,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_in.value);
        return Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: widget.forced ? null : _close,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22 * t, sigmaY: 22 * t),
                child: ColoredBox(color: RvC.wine.withValues(alpha: 0.72 * t)),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: t,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(center: Alignment(0, -0.2), radius: 0.9, colors: [Color(0x33E0123F), Color(0x00E0123F)]),
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: Opacity(
              opacity: t,
              child: Transform.translate(offset: Offset(0, (1 - t) * 24), child: Transform.scale(scale: 0.96 + 0.04 * t, child: child)),
            ),
          ),
        ]);
      },
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: RvGlass(
              radius: 30,
              blur: 34,
              padding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
              child: AutofillGroup(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const _RLogo(size: 34),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Revline', style: rvPj(14, c: Colors.white, w: FontWeight.w700, ls: I18n.isArabic ? 0 : 3.2)),
                        Text(widget.forced ? 'Session locked' : 'Switch user', style: rvInter(11.5, c: AppColors.textTertiary)),
                      ]),
                    ),
                    if (!widget.forced) const _CloseBtn(),
                  ]),
                  const SizedBox(height: 22),
                  Text(widget.forced ? 'Sign in to continue' : 'Who is using the console?', style: rvPj(20, c: Colors.white, w: FontWeight.w700, ls: -0.4)),
                  const SizedBox(height: 6),
                  Text(
                    widget.forced
                        ? 'The previous staff session is no longer valid. Sign in as a staff member or as the owner.'
                        : 'Staff only see the sections the owner has granted. Your Firebase owner session stays signed in.',
                    style: rvInter(12, c: AppColors.textTertiary, h: 1.45),
                  ),
                  const SizedBox(height: 18),
                  const RvLabel('Role'),
                  RvGlassTabs(
                    items: const ['staff', 'manager', 'owner'],
                    labels: const {'staff': 'Staff', 'manager': 'Manager', 'owner': 'Owner'},
                    value: _role,
                    expand: true,
                    minItem: 90,
                    onChanged: (v) => setState(() {
                      _role = v;
                      _error = null;
                    }),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 360),
                    curve: RvC.ease,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SizeTransition(sizeFactor: a, alignment: Alignment.topCenter, child: c)),
                      child: emailVisible
                          ? Padding(
                              key: const ValueKey('email'),
                              padding: const EdgeInsets.only(top: 16),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                const RvLabel('Email'),
                                RvField(
                                  controller: _email,
                                  hint: 'staff@example.com',
                                  icon: LucideIcons.mail,
                                  keyboard: TextInputType.emailAddress,
                                  autofillHints: const [AutofillHints.username, AutofillHints.email],
                                  onSubmitted: (_) => _passFocus.requestFocus(),
                                ),
                              ]),
                            )
                          : const SizedBox(key: ValueKey('none'), width: double.infinity),
                    ),
                  ),
                  if (manager) ...[
                    const SizedBox(height: 16),
                    const RvMiniNote(
                      icon: LucideIcons.info,
                      color: RvC.gold,
                      text: 'Manager sign-in is not available yet: this workspace has no separate manager identity. Give managers a staff sign-in with the permissions they need.',
                    ),
                  ] else ...[
                    const SizedBox(height: 14),
                    RvLabel(_role == 'owner' ? 'Owner password' : 'Password'),
                    RvField(
                      controller: _pass,
                      focusNode: _passFocus,
                      hint: '••••••••',
                      icon: LucideIcons.lock,
                      obscure: !_show,
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => _submit(),
                      trailing: IconButton(
                        tooltip: tr(_show ? 'Hide password' : 'Show password'),
                        icon: Icon(_show ? LucideIcons.eyeOff : LucideIcons.eye, size: 15, color: AppColors.textTertiary),
                        onPressed: () => setState(() => _show = !_show),
                      ),
                    ),
                  ],
                  AnimatedSize(
                    duration: RvC.fast,
                    child: _error == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Row(children: [
                              const Icon(LucideIcons.alertCircle, size: 14, color: RvC.down),
                              const SizedBox(width: 8),
                              Expanded(child: Text(tr(_error!), style: rvInter(12, c: const Color(0xFFFF8CA2)))),
                            ]),
                          ),
                  ),
                  const SizedBox(height: 20),
                  RvBtn(
                    label: _busy ? 'Signing in…' : 'Sign in',
                    icon: LucideIcons.logIn,
                    filled: true,
                    onTap: manager || _busy ? null : _submit,
                  ),
                  if (!widget.forced) ...[
                    const SizedBox(height: 8),
                    RvBtn(label: 'Cancel', color: AppColors.textSecondary, onTap: _close),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseBtn extends ConsumerWidget {
  const _CloseBtn();
  @override
  Widget build(BuildContext context, WidgetRef ref) => RvIconAction(
        icon: LucideIcons.x,
        tooltip: 'Close',
        onTap: () => ref.read(staffSignInOpenProvider.notifier).state = false,
      );
}

/// Personel modunda içerik üstündeki ince şerit: kim oturumda + kullanıcı değiştir.
class StaffModeBar extends ConsumerWidget {
  const StaffModeBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(accessScopeProvider);
    if (scope.isOwner || scope.locked) return const SizedBox.shrink();
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [RvC.red.withValues(alpha: 0.22), RvC.wine.withValues(alpha: 0.4)]),
        border: const Border(bottom: BorderSide(color: AppColors.hairline)),
      ),
      child: Row(children: [
        const Icon(LucideIcons.userCheck, size: 14, color: RvC.redHi),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${tr('Staff mode')} · ${scope.staffName} · ${scope.permissions.length} ${tr('permissions')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: rvInter(11.5, c: Colors.white.withValues(alpha: 0.85), w: FontWeight.w500),
          ),
        ),
        RvTap(
          radius: 8,
          onTap: () => ref.read(staffSignInOpenProvider.notifier).state = true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(LucideIcons.repeat, size: 13, color: Colors.white),
              const SizedBox(width: 6),
              Text('Switch user', style: rvInter(11.5, c: Colors.white, w: FontWeight.w600)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Personelin görüntüleme izni olmayan bir sayfaya girdiğinde gösterilir (rota koruması).
class NoAccessPage extends ConsumerWidget {
  const NoAccessPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(accessScopeProvider);
    final first = scope.firstAllowedRoute();
    return Stack(fit: StackFit.passthrough, children: [
      const Positioned.fill(child: RvBackdrop()),
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: RvEmpty(
              icon: LucideIcons.lock,
              title: 'Access restricted',
              message: scope.locked ? 'Sign in to continue.' : 'Your account does not have permission to open this page. Ask the center owner for access.',
              action: first == null || scope.locked
                  ? RvPrimaryButton(icon: LucideIcons.repeat, label: 'Switch user', onTap: () => ref.read(staffSignInOpenProvider.notifier).state = true)
                  : RvPrimaryButton(icon: LucideIcons.arrowRight, label: 'Go to an allowed page', onTap: () => GoRouter.of(context).go(first)),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Personelin şube kısıtı: aktif şube izinli değilse ilk izinli şubeye geçer.
String? allowedBranchFallback(AccessScope scope, String currentKey, List<String> allKeys) {
  if (scope.isOwner || scope.canBranch(currentKey)) return null;
  for (final k in allKeys) {
    if (scope.canBranch(k)) return k;
  }
  return null;
}

/// REVLINE yazısının yanındaki logo: assets/images/r_logo, centerCrop (BoxFit.cover).
class _RLogo extends StatelessWidget {
  const _RLogo({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.28),
        child: Image.asset(
          'assets/images/r_logo.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          alignment: Alignment.center,
          errorBuilder: (_, __, ___) => BrandMark(size: size),
        ),
      ),
    );
  }
}
