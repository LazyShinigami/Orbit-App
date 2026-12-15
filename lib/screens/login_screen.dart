import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../auth/auth_service.dart';
import '../theme/app_theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.auth});
  final AuthService auth;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _isSignup = false;
  bool _hidePassword = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_isSignup) {
        await widget.auth.createAccount(
          email: _email.text,
          password: _password.text,
        );
      } else {
        await widget.auth.signIn(email: _email.text, password: _password.text);
      }
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _messageFor(e.code));
    } catch (_) {
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.signInWithGoogle();
    } on GoogleSignInException catch (error) {
      if (error.code != GoogleSignInExceptionCode.canceled && mounted) {
        setState(
          () => _error = 'Google sign-in didn’t complete. Please try again.',
        );
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() => _error = _messageFor(error.code));
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Google sign-in isn’t configured yet for this app.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _messageFor(String code) => switch (code) {
    'invalid-email' => 'That email address doesn’t look right.',
    'user-not-found' ||
    'invalid-credential' ||
    'wrong-password' => 'Email or password is incorrect.',
    'email-already-in-use' => 'An account already exists for that email.',
    'weak-password' => 'Choose a password with at least 6 characters.',
    'network-request-failed' =>
      'You appear to be offline. Try again when connected.',
    'too-many-requests' => 'Too many attempts. Take a moment, then try again.',
    'operation-not-allowed' =>
      'This sign-in method is not enabled for this Firebase project yet.',
    _ =>
      'We couldn’t ${_isSignup ? 'create your account' : 'sign you in'}. Please try again.',
  };

  Future<void> _forgotPassword() async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(
        () => _error = 'Enter your email above, then tap “Forgot password?”.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.auth.sendPasswordReset(email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'If an account exists for that email, a reset link is on its way.',
          ),
        ),
      );
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _messageFor(e.code));
    } catch (_) {
      setState(
        () => _error = 'We couldn’t send a reset link. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = isDark ? Colors.white : AppTheme.ink;
    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xff101221)
          : const Color(0xfff7f6fb),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppTheme.teal,
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.teal.withValues(alpha: .30),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.all_inclusive,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Text(
                          'orbit',
                          style: TextStyle(
                            color: foreground,
                            fontWeight: FontWeight.w800,
                            fontSize: 19,
                            letterSpacing: -.5,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () {},
                          tooltip: 'Theme',
                          icon: Icon(
                            Icons.dark_mode_outlined,
                            color: foreground.withValues(alpha: .65),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 34),
                    SizedBox(
                      height: math.min(194, constraints.maxWidth * .52),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned(
                            left: 8,
                            top: 29,
                            child: Transform.rotate(
                              angle: -.12,
                              child: _orbitCard(
                                isDark,
                                width: 113,
                                height: 114,
                                tint: const Color(0xffb6a7ff),
                                icon: Icons.key_rounded,
                                tag: 'PRIVATE',
                              ),
                            ),
                          ),
                          Positioned(
                            right: 10,
                            top: 17,
                            child: Transform.rotate(
                              angle: .13,
                              child: _orbitCard(
                                isDark,
                                width: 119,
                                height: 128,
                                tint: const Color(0xff7de2cf),
                                icon: Icons.shield_rounded,
                                tag: 'YOURS',
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 5,
                            child: Transform.rotate(
                              angle: -.025,
                              child: Container(
                                width: constraints.maxWidth * .57,
                                height: 70,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xff6d59d9),
                                      Color(0xff5141ae),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(22),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(
                                        0xff6550cf,
                                      ).withValues(alpha: .30),
                                      blurRadius: 23,
                                      offset: const Offset(0, 12),
                                    ),
                                  ],
                                ),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.auto_awesome,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                    SizedBox(width: 9),
                                    Text(
                                      'your orbit, in sync',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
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
                    const SizedBox(height: 25),
                    Text(
                      _isSignup
                          ? 'Make space for\nyour passwords.'
                          : 'Your little universe\nawaits.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 31,
                        height: 1.05,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.1,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _isSignup
                          ? 'One calm place for all the things you sign into.'
                          : 'One quiet place for all the things you sign into.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: foreground.withValues(alpha: .58),
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 27),
                    Container(
                      padding: const EdgeInsets.all(21),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xff1c2034) : Colors.white,
                        borderRadius: BorderRadius.circular(27),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: .07)
                              : Colors.white,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(
                              0xff33304e,
                            ).withValues(alpha: isDark ? .26 : .09),
                            blurRadius: 32,
                            offset: const Offset(0, 15),
                          ),
                        ],
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _isSignup
                                  ? 'Create your account'
                                  : 'Welcome back',
                              style: TextStyle(
                                color: foreground,
                                fontWeight: FontWeight.w800,
                                fontSize: 18,
                              ),
                            ),
                            const SizedBox(height: 17),
                            TextFormField(
                              controller: _email,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Email address',
                                prefixIcon: Icon(Icons.alternate_email_rounded),
                              ),
                              validator: (value) =>
                                  value == null || !value.trim().contains('@')
                                  ? 'Enter a valid email address'
                                  : null,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _password,
                              obscureText: _hidePassword,
                              textInputAction: TextInputAction.done,
                              autofillHints: _isSignup
                                  ? const [AutofillHints.newPassword]
                                  : const [AutofillHints.password],
                              onFieldSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(
                                  Icons.lock_outline_rounded,
                                ),
                                suffixIcon: IconButton(
                                  onPressed: () => setState(
                                    () => _hidePassword = !_hidePassword,
                                  ),
                                  icon: Icon(
                                    _hidePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: (value) =>
                                  value == null || value.length < 6
                                  ? 'Use at least 6 characters'
                                  : null,
                            ),
                            if (!_isSignup)
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: _busy ? null : _forgotPassword,
                                  child: const Text('Forgot password?'),
                                ),
                              ),
                            if (_error != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  _error!,
                                  style: const TextStyle(
                                    color: Color(0xffba3c5b),
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 4),
                            SizedBox(
                              height: 52,
                              child: FilledButton(
                                onPressed: _busy ? null : _submit,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.teal,
                                  foregroundColor: const Color(0xff171425),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                child: _busy
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Text(
                                        _isSignup
                                            ? 'Create account'
                                            : 'Sign in',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 15),
                            Row(
                              children: [
                                Expanded(
                                  child: Divider(
                                    color: foreground.withValues(alpha: .11),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Text(
                                    'OR',
                                    style: TextStyle(
                                      color: foreground.withValues(alpha: .43),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Divider(
                                    color: foreground.withValues(alpha: .11),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 15),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _signInWithGoogle,
                              icon: const Icon(
                                Icons.g_mobiledata_rounded,
                                size: 25,
                              ),
                              label: const Text('Continue with Google'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: foreground.withValues(
                                  alpha: .88,
                                ),
                                minimumSize: const Size.fromHeight(48),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(15),
                                ),
                                side: BorderSide(
                                  color: foreground.withValues(alpha: .12),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 15),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _isSignup
                              ? 'Already have an account?'
                              : 'New around here?',
                          style: TextStyle(
                            color: foreground.withValues(alpha: .65),
                          ),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                  _isSignup = !_isSignup;
                                  _error = null;
                                }),
                          child: Text(
                            _isSignup ? 'Sign in' : 'Create an account',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Your passwords stay yours. Always.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: foreground.withValues(alpha: .42),
                        fontSize: 11,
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

  Widget _orbitCard(
    bool dark, {
    required double width,
    required double height,
    required Color tint,
    required IconData icon,
    required String tag,
  }) => Container(
    width: width,
    height: height,
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: dark ? const Color(0xff22263b) : Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: tint.withValues(alpha: .27)),
      boxShadow: [
        BoxShadow(
          color: tint.withValues(alpha: .22),
          blurRadius: 18,
          offset: const Offset(0, 10),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: tint, size: 20),
        const Spacer(),
        Text(
          tag,
          style: TextStyle(
            color: dark ? Colors.white60 : AppTheme.muted,
            fontSize: 9,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: width * .56,
          height: 5,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: .35),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ],
    ),
  );
}
