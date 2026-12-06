import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/code_registry.dart';
import '../../core/router/registration_flow.dart';
import '../../providers/providers.dart';
import 'widgets/auth_shell.dart';
import 'widgets/trial_started_view.dart';
import '../../core/i18n/i18n.dart';

// ═══════════════════════════════════════════════════════════════
//  SERVICE CODE HELPERS
// ═══════════════════════════════════════════════════════════════
String _firstWordClean(String name) {
  for (final w in name.trim().split(RegExp(r'\s+'))) {
    final c = w.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (c.isNotEmpty) return c;
  }
  return '';
}

String _servicePrefix(String name) {
  var base = _firstWordClean(name);
  if (base.isEmpty) base = 'CENTER';
  if (base.length < 5) base = base.padRight(5, 'X');
  return base.substring(0, 5);
}

String _randomString(int length) {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final rand = Random();
  return List.generate(length, (_) => chars[rand.nextInt(chars.length)]).join();
}

// ═══════════════════════════════════════════════════════════════
//  REGISTER PAGE
// ═══════════════════════════════════════════════════════════════
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage>
    with SingleTickerProviderStateMixin {
  final _center = TextEditingController();
  final _slogan = TextEditingController();
  final _owner = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  late final AnimationController _shake;

  int _step = 0; // 0 = center, 1 = account, 2 = code generation, 3 = trial started
  int _trialEnd = 0;
  bool _saving = false;
  String? _error;
  String _code = '';

  @override
  void initState() {
    super.initState();
    _shake = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );
  }

  @override
  void dispose() {
    for (final c in [
      _center,
      _slogan,
      _owner,
      _phone,
      _address,
      _email,
      _password,
    ]) {
      c.dispose();
    }
    _shake.dispose();
    super.dispose();
  }

  // ───────────── helpers ─────────────
  void _fail(String message) {
    if (!mounted) return;
    setState(() => _error = message);
    _shake.forward(from: 0);
  }

  String _buildCode() => '${_servicePrefix(_center.text)}-${_randomString(4)}';

  /// Eski kontrol (kayıt defterinden önceki merkezler için). Asıl, eşzamanlılığa dayanıklı koruma
  /// [CodeRegistry.claimCenter]'dır; sorgu yapılamazsa kayıt defteri karar verir.
  Future<bool> _isCodeTaken(DatabaseReference db, String code) async {
    try {
      final snap = await db
          .child('merchants')
          .orderByChild('serviceCode')
          .equalTo(code)
          .limitToFirst(1)
          .once();
      return snap.snapshot.exists;
    } catch (_) {
      return false;
    }
  }

  String _friendlyError(Object e) {
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'email-already-in-use':
          return 'This email is already registered. Try signing in instead.';
        case 'invalid-email':
          return 'That email address looks invalid.';
        case 'weak-password':
          return 'Choose a stronger password (min 6 characters).';
        case 'network-request-failed':
          return 'Network error. Check your connection and try again.';
        case 'operation-not-allowed':
          return 'Email sign-up is disabled for this project.';
        default:
          return e.message ?? 'Registration failed. Please try again.';
      }
    }
    if (e is StateError && e.message == 'code-unavailable') {
      return 'We could not reserve a unique service code. Please try again.';
    }
    return 'Registration failed: $e';
  }

  // ───────────── flow ─────────────
  void _next() {
    if (_center.text.trim().isEmpty) {
      _fail('Enter your center name to continue.');
      return;
    }
    setState(() {
      _error = null;
      _step = 1;
    });
  }

  void _submitRegistration() {
    final email = _email.text.trim();

    if (_center.text.trim().isEmpty) {
      setState(() => _step = 0);
      _fail('Enter your center name to continue.');
      return;
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _fail('Enter a valid work email.');
      return;
    }
    if (_password.text.trim().length < 6) {
      _fail('Password must be at least 6 characters.');
      return;
    }

    setState(() {
      _error = null;
      _saving = false;
      _code = _buildCode();
      _step = 2;
    });
  }

  void _backToDetails() {
    setState(() {
      _error = null;
      _saving = false;
      _step = 1;
    });
  }

  Future<void> _finalizeRegistration() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final db = FirebaseDatabase.instance.ref();

    // Firebase kullanıcıyı hemen oturum açmış sayar; router bizi panele atmasın,
    // önce "deneme başladı" ekranı gösterilecek.
    RegistrationFlow.pending = true;

    try {
      var finalCode = _code;
      var attempts = 0;
      while (await _isCodeTaken(db, finalCode)) {
        attempts++;
        if (attempts >= 8) throw StateError('code-unavailable');
        finalCode = _buildCode();
      }
      if (mounted && finalCode != _code) setState(() => _code = finalCode);

      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text.trim(),
      );
      final user = cred.user;
      if (user == null) throw StateError('no-user');

      final uid = user.uid;

      // Kodu platform/branchCodes kayıt defterinde transaction ile rezerve et (merkez ve şube
      // kodları tek ad alanı). Eşzamanlı iki kayıtta aynı kodu yalnızca biri alabilir; kaybeden
      // yeni bir kod üretir. Kayıt defterine yazılamazsa (izin/ağ) yukarıdaki eski kontrol geçerlidir.
      var claimTries = 0;
      while (true) {
        final claim = await CodeRegistry.claimCenter(uid, finalCode);
        if (claim != CodeClaim.taken) break;
        claimTries++;
        if (claimTries >= 8) {
          try {
            await user.delete();
          } catch (_) {}
          throw StateError('code-unavailable');
        }
        do {
          finalCode = _buildCode();
        } while (await _isCodeTaken(db, finalCode));
      }
      if (mounted && finalCode != _code) setState(() => _code = finalCode);

      final trialEnd =
          DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch;

      try {
        await db.child('merchants').child(uid).set({
          'name': _center.text.trim(),
          'slogan': _slogan.text.trim(),
          'ownerName': _owner.text.trim(),
          'phone': _phone.text.trim(),
          'address': _address.text.trim(),
          'email': _email.text.trim(),
          'serviceCode': finalCode,
          'subscription': {
            'active': true,
            'plan': 'trial',
            'trialEndsAt': trialEnd,
          },
          'primaryColor': '#8B1528',
          'secondaryColor': '#A62B3F',
          'createdAt': ServerValue.timestamp,
        });
      } catch (e) {
        await CodeRegistry.releaseCenter(uid, finalCode);
        try {
          await user.delete();
        } catch (_) {}
        rethrow;
      }

      ref.read(sessionProvider.notifier).signInAs(
        name: _owner.text.trim(),
        email: _email.text.trim(),
      );

      if (!mounted) {
        RegistrationFlow.pending = false;
        return;
      }
      setState(() {
        _saving = false;
        _error = null;
        _trialEnd = trialEnd;
        _step = 3;
      });
    } catch (e) {
      RegistrationFlow.pending = false;
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _friendlyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      cardTitle: _step == 3
          ? 'Welcome to Revline'
          : (_step == 2
          ? 'Service code'
          : (_step == 0 ? 'Create your center' : 'Account details')),
      cardSubtitle: _step == 3
          ? 'Your free trial is now active'
          : _step == 2
          ? 'Locked to your center profile'
          : (_step == 0
          ? 'Step 01 of 02 · Center identity'
          : 'Step 02 of 02 · Credentials & location'),
      quote: 'Your customers only ever need one thing from you: the code.',
      author: 'Revline Onboarding',
      footer: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              'Already have a center?',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AuthTheme.body(11.5, color: AuthTheme.textSecondary),
            ),
          ),
          const SizedBox(width: 6),
          AuthTextLink(
            label: 'Sign in',
            size: 11.5,
            onTap: () => context.go('/login'),
          ),
        ],
      ),
      children: AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        reverseDuration: const Duration(milliseconds: 140),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        child: _step == 3
            ? SizedBox(
          key: const ValueKey('trial'),
          width: double.infinity,
          child: TrialStartedView(
            centerName: _center.text.trim(),
            serviceCode: _code,
            trialEnd: _trialEnd,
            onOpenDashboard: () {
              RegistrationFlow.pending = false;
              context.go('/app/dashboard');
            },
            onViewPlans: () {
              RegistrationFlow.pending = false;
              context.go('/app/subscription');
            },
          ),
        )
            : _step == 2
            ? SizedBox(
          key: const ValueKey('gen'),
          width: double.infinity,
          child: _CodeGenerationView(
            code: _code,
            saving: _saving,
            errorMsg: _error,
            onConfirm: _finalizeRegistration,
            onEdit: _backToDetails,
          ),
        )
            : SizedBox(
          key: ValueKey('form-$_step'),
          width: double.infinity,
          child: _buildForm(),
        ),
      ),
    );
  }

  List<Widget> _fields() {
    if (_step == 0) {
      return [
        AuthField(
          controller: _center,
          label: 'Center name',
          hint: 'Center name',
          icon: CupertinoIcons.building_2_fill,
          textInputAction: TextInputAction.next,
        ),
        AuthField(
          controller: _slogan,
          label: 'Slogan',
          hint: 'Slogan',
          icon: CupertinoIcons.tag,
          textInputAction: TextInputAction.next,
        ),
        AuthField(
          controller: _owner,
          label: 'Owner name',
          hint: 'Owner name',
          icon: CupertinoIcons.person,
          textInputAction: TextInputAction.next,
        ),
        AuthField(
          controller: _phone,
          label: 'Phone',
          hint: 'Phone number',
          icon: CupertinoIcons.phone,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s]')),
          ],
          onSubmitted: (_) => _next(),
        ),
        AnimatedBuilder(
          animation: _center,
          builder: (context, _) => _CodePreview(name: _center.text),
        ),
      ];
    }

    return [
      AuthField(
        controller: _email,
        label: 'Work email',
        hint: 'Work email',
        icon: CupertinoIcons.mail,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
      ),
      AuthField(
        controller: _password,
        label: 'Password',
        hint: 'Password (min 6 chars)',
        icon: CupertinoIcons.lock,
        obscure: true,
        textInputAction: TextInputAction.next,
      ),
      AuthField(
        controller: _address,
        label: 'Address',
        hint: 'Address',
        icon: CupertinoIcons.location,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submitRegistration(),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
        child: Row(
          children: [
            const Icon(CupertinoIcons.layers, size: 14, color: AuthTheme.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Your trial includes 1 branch. Add more with Premium or Enterprise.',
                style: AuthTheme.body(11, color: AuthTheme.textMuted),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _buildForm() {
    final fields = _fields();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepTracker(step: _step),
        const SizedBox(height: 14),
        AnimatedBuilder(
          animation: _shake,
          builder: (context, child) {
            final t = _shake.value;
            final dx = sin(t * pi * 7) * (1 - t) * 10;
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < fields.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: fields[i],
                ),
            ],
          ),
        ),
        AuthErrorBanner(message: _error),
        const SizedBox(height: 12),
        Row(
          children: [
            if (_step == 1) ...[
              AuthButton(
                label: 'Back',
                ghost: true,
                onTap: () => setState(() {
                  _error = null;
                  _step = 0;
                }),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: AuthButton(
                label: _step == 0 ? 'Continue' : 'Create Center',
                icon: CupertinoIcons.arrow_right,
                expand: true,
                onTap: _step == 0 ? _next : _submitRegistration,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════
//  STEP TRACKER
// ═══════════════════════════════════════════════════════════════
class _StepTracker extends StatelessWidget {
  const _StepTracker({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          'STEP 0${step + 1} / 02',
          style: AuthTheme.label(10, color: AuthTheme.crimsonSoft),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Row(
            children: [
              for (var i = 0; i < 2; i++)
                Expanded(
                  child: Container(
                    height: 3.5,
                    margin: EdgeInsets.only(right: i == 0 ? 6 : 0),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: AnimatedFractionallySizedBox(
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutCubic,
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: i <= step ? 1.0 : 0.0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: AuthTheme.ctaGradient,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════
//  LIVE CODE PREVIEW (Lighter Smooth Blur + Soft Shadow, Stroke-Free)
// ═══════════════════════════════════════════════════════════════
class _CodePreview extends StatelessWidget {
  const _CodePreview({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final raw = _firstWordClean(name);
    final ghost = raw.isEmpty ? '•' : 'X';

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.16),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            color: AuthTheme.glassInput,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(
                      CupertinoIcons.lock_fill,
                      size: 11,
                      color: AuthTheme.crimsonSoft,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'SERVICE CODE PREVIEW',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AuthTheme.label(9.5, color: AuthTheme.crimsonSoft),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < 5; i++)
                        _PreviewBox(
                          char: i < raw.length ? raw[i] : ghost,
                          filled: i < raw.length,
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Text(
                          '-',
                          style: AuthTheme.mono(15, color: AuthTheme.textMuted),
                        ),
                      ),
                      for (var i = 0; i < 4; i++)
                        const _PreviewBox(char: '?', filled: false),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Locked once generated from your center name.',
                  style: AuthTheme.body(11, color: AuthTheme.textMuted, height: 1.35),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewBox extends StatelessWidget {
  const _PreviewBox({required this.char, required this.filled});
  final String char;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 26,
      height: 32,
      margin: const EdgeInsets.only(right: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: filled
            ? AuthTheme.crimson.withOpacity(0.32)
            : Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        char,
        style: AuthTheme.mono(
          13,
          color: filled ? Colors.white : AuthTheme.textSecondary,
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
//  CODE GENERATION VIEW
// ═══════════════════════════════════════════════════════════════
class _CodeGenerationView extends StatefulWidget {
  const _CodeGenerationView({
    required this.code,
    required this.saving,
    required this.onConfirm,
    required this.onEdit,
    this.errorMsg,
  });

  final String code;
  final bool saving;
  final VoidCallback onConfirm;
  final VoidCallback onEdit;
  final String? errorMsg;

  @override
  State<_CodeGenerationView> createState() => _CodeGenerationViewState();
}

class _CodeGenerationViewState extends State<_CodeGenerationView>
    with TickerProviderStateMixin {
  static const int _totalMs = 2200;
  static const String _pool = 'ABCDEFGHJKLMNPQRSTUVWXYZ0123456789';
  static const List<String> _stages = [
    'Reading center name…',
    'Locking prefix…',
    'Generating suffix…',
    'Checking uniqueness…',
  ];

  late final AnimationController _gen;
  late final AnimationController _burst;

  bool _done = false;
  bool _copied = false;
  Timer? _copyTimer;

  @override
  void initState() {
    super.initState();
    _gen = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _totalMs),
    );
    _burst = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );

    _gen.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
        _burst.forward(from: 0);
        HapticFeedback.mediumImpact();
      }
    });
    _gen.forward();
  }

  @override
  void dispose() {
    _copyTimer?.cancel();
    _gen.dispose();
    _burst.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    _copyTimer?.cancel();
    _copyTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Widget _codeRow(double g) {
    final target = widget.code.padRight(10, 'X');
    final tick = ((g * _totalMs) / 80).floor();
    final items = <Widget>[];

    for (var i = 0; i < 10; i++) {
      if (i == 5) {
        items.add(
          SizedBox(
            width: 14,
            child: Center(
              child: Text(
                '-',
                style: AuthTheme.mono(18, color: AuthTheme.textMuted),
              ),
            ),
          ),
        );
        continue;
      }

      final k = i < 5 ? i : i - 1;
      final lockAt = k < 5 ? 0.16 + 0.07 * k : 0.58 + 0.09 * (k - 5);
      final locked = g >= lockAt;
      final ch = locked
          ? target[i]
          : _pool[Random(tick * 131 + i * 17).nextInt(_pool.length)];

      items.add(
        SizedBox(
          width: 24,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ch,
                style: AuthTheme.mono(
                  20,
                  color: locked ? Colors.white : AuthTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                height: 2.5,
                width: 16,
                decoration: BoxDecoration(
                  color: locked ? AuthTheme.crimsonGlow : Colors.white24,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: items,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedBuilder(
          animation: _gen,
          builder: (context, _) {
            final g = _gen.value;
            final p = Curves.easeInOut.transform(g);
            final stage = g < 0.25 ? 0 : (g < 0.55 ? 1 : (g < 0.85 ? 2 : 3));

            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.18),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    color: AuthTheme.glassInput,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Text(
                              'SERVICE CODE',
                              style: AuthTheme.label(9.5, color: AuthTheme.textMuted),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AuthTheme.crimson.withOpacity(0.26),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                _done ? 'LOCKED' : 'GENERATING',
                                style: AuthTheme.label(
                                  8.5,
                                  color: AuthTheme.crimsonSoft,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: 82,
                          height: 82,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CustomPaint(
                                size: const Size(82, 82),
                                painter: _ReactorPainter(gen: _gen, burst: _burst),
                              ),
                              Icon(
                                _done
                                    ? CupertinoIcons.checkmark_seal_fill
                                    : CupertinoIcons.lock_fill,
                                size: 21,
                                color: _done
                                    ? AuthTheme.crimsonGlow
                                    : Colors.white70,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        _codeRow(g),
                        const SizedBox(height: 14),
                        if (!_done) ...[
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _stages[stage],
                                  style: AuthTheme.body(
                                    11.5,
                                    color: AuthTheme.textSecondary,
                                  ),
                                ),
                              ),
                              Text(
                                '${(p * 100).round()}%',
                                style: AuthTheme.mono(
                                  11.5,
                                  color: AuthTheme.crimsonSoft,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: p,
                              minHeight: 3.5,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                AuthTheme.crimsonGlow,
                              ),
                            ),
                          ),
                        ] else ...[
                          Text(
                            'Customers enter this code to link with your center.',
                            textAlign: TextAlign.center,
                            style: AuthTheme.body(
                              11.5,
                              color: AuthTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          AuthButton(
                            label: _copied ? 'Copied' : 'Copy code',
                            icon: _copied
                                ? CupertinoIcons.checkmark
                                : CupertinoIcons.doc_on_doc,
                            ghost: true,
                            dense: true,
                            onTap: _copy,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        AuthErrorBanner(message: widget.errorMsg),
        if (_done) ...[
          const SizedBox(height: 16),
          AuthButton(
            label:
            widget.saving ? 'Creating console…' : 'Confirm & Open Console',
            icon: CupertinoIcons.checkmark_alt,
            expand: true,
            loading: widget.saving,
            onTap: widget.saving ? null : widget.onConfirm,
          ),
          const SizedBox(height: 8),
          Center(
            child: AuthTextLink(
              label: 'Edit center details',
              size: 11.5,
              color: AuthTheme.textSecondary,
              onTap: widget.saving ? null : widget.onEdit,
            ),
          ),
        ],
      ],
    );
  }
}

class _ReactorPainter extends CustomPainter {
  _ReactorPainter({
    required this.gen,
    required this.burst,
  }) : super(repaint: Listenable.merge([gen, burst]));

  final Animation<double> gen;
  final Animation<double> burst;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 6;
    final p = Curves.easeInOut.transform(gen.value);

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = Colors.white.withOpacity(0.14),
    );
    if (p > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -pi / 2,
        2 * pi * p,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(AuthTheme.crimson, AuthTheme.crimsonGlow, p)!,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}