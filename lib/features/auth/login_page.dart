import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/providers.dart';
import '../../shared/widgets/toast.dart';
import 'widgets/auth_shell.dart';
import 'widgets/watch_demo_player.dart';
import '../../core/i18n/i18n.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.next});
  final String? next;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage>
    with SingleTickerProviderStateMixin {
  final _email = TextEditingController();
  final _password = TextEditingController();
  late final AnimationController _shake;

  bool _busy = false;
  bool _resetting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _shake = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
    _shake.forward(from: 0);
  }

  String _message(String code) {
    switch (code) {
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Invalid email or password.';
      case 'invalid-email':
        return 'That email address looks invalid.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again in a few minutes.';
      case 'network-request-failed':
        return 'Network error. Check your connection and try again.';
      default:
        return 'Authentication failed.';
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final email = _email.text.trim();
    final password = _password.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _fail('Please enter email and password.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (cred.user != null) {
        ref.read(sessionProvider.notifier).signInAs(
          name: cred.user!.displayName ?? 'Center Owner',
          email: cred.user!.email ?? '',
        );

        if (!mounted) return;
        Toast.show(context, title: 'Signed in', message: 'Welcome back.');
        context.go(widget.next ?? '/app/dashboard');
      } else {
        _fail('Authentication failed.');
      }
    } on FirebaseAuthException catch (e) {
      _fail(_message(e.code));
    } catch (e) {
      _fail(e.toString());
    }
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (email.isEmpty) {
      _fail('Enter your work email first, then tap "Forgot password?".');
      return;
    }
    setState(() {
      _resetting = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      setState(() => _resetting = false);
      Toast.show(
        context,
        title: 'Reset link sent',
        message: 'Check $email for instructions.',
      );
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _resetting = false);
      _fail(_message(e.code));
    } catch (e) {
      if (mounted) setState(() => _resetting = false);
      _fail(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      cardTitle: 'Welcome back',
      cardSubtitle: 'Sign in to your account to continue',
      quote: 'We replaced three tools and a WhatsApp group with one panel.',
      author: 'Fahd Ehab · Revline',
      demoStart: WatchDemoStart.login,
      footer: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              "Don't have an account?",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AuthTheme.body(11.5, color: AuthTheme.textSecondary),
            ),
          ),
          const SizedBox(width: 6),
          AuthTextLink(
            label: 'Create account',
            size: 11.5,
            onTap: () => context.go('/register'),
          ),
        ],
      ),
      children: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                AuthReveal(
                  delay: const Duration(milliseconds: 60),
                  child: AuthField(
                    controller: _email,
                    label: 'Email address',
                    hint: 'Email address',
                    icon: CupertinoIcons.mail,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    hasError: _error != null,
                  ),
                ),
                const SizedBox(height: 15),
                AuthReveal(
                  delay: const Duration(milliseconds: 120),
                  child: AuthField(
                    controller: _password,
                    label: 'Password',
                    hint: 'Password',
                    icon: CupertinoIcons.lock,
                    obscure: true,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.password],
                    hasError: _error != null,
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          AuthReveal(
            delay: const Duration(milliseconds: 170),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AuthTextLink(
                label: 'Forgot password?',
                size: 11,
                onTap: (_busy || _resetting) ? null : _forgot,
              ),
            ),
          ),
          AuthErrorBanner(message: _error),
          const SizedBox(height: 40),
          AuthReveal(
            delay: const Duration(milliseconds: 220),
            child: AuthButton(
              label: _busy ? 'Signing in…' : 'Sign In',
              icon: CupertinoIcons.arrow_right,
              expand: true,
              loading: _busy,
              onTap: _busy ? null : _submit,
            ),
          ),
        ],
      ),
    );
  }
}