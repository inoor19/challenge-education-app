import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/models/api_models.dart';
import '../../../core/providers/api_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../setup/screens/select_grade_screen.dart';
import '../providers/auth_provider.dart';
import 'login_screen.dart';

/// Where a signed-in user lands: the verify screen until their email is
/// confirmed, the home screen after.
Widget screenAfterSignIn(AuthUser? user, {bool codeAlreadySent = false}) {
  if (user != null && !user.emailVerified) {
    return VerifyEmailScreen(codeAlreadySent: codeAlreadySent);
  }
  return const SelectGradeScreen();
}

class VerifyEmailScreen extends ConsumerStatefulWidget {
  /// True right after registration, which already emailed the first code;
  /// otherwise the screen requests one when it opens.
  final bool codeAlreadySent;

  const VerifyEmailScreen({super.key, this.codeAlreadySent = false});

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  static const _resendCooldown = 60;

  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();

  bool _isVerifying = false;
  bool _isSending = false;
  String? _error;
  String? _info;
  int _secondsLeft = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.codeAlreadySent) {
      _info = 'أرسلنا رمز التحقق إلى بريدك الإلكتروني.';
      _startCooldown();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _sendCode());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _secondsLeft = _resendCooldown);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 0) timer.cancel();
    });
  }

  Future<void> _sendCode() async {
    setState(() {
      _isSending = true;
      _error = null;
    });
    try {
      final message =
          await ref.read(apiClientProvider).sendEmailVerificationCode();
      if (!mounted) return;
      setState(() => _info = message);
      _startCooldown();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppError.message(
            e,
            fallback: 'تعذر إرسال الرمز. حاول مجدداً.',
          ));
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _verify() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isVerifying = true;
      _error = null;
    });
    try {
      await ref
          .read(authProvider.notifier)
          .verifyEmail(_codeController.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تم تأكيد بريدك الإلكتروني.'),
        backgroundColor: AppTheme.success,
      ));
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const SelectGradeScreen()),
        (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppError.message(
            e,
            fallback: 'تعذر تأكيد الرمز. حاول مجدداً.',
          ));
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  Future<void> _signOut() async {
    if (!await confirmLogout(context)) return;
    await ref.read(authProvider.notifier).logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = ref.watch(authProvider).user?.email ?? '';
    final busy = _isVerifying || _isSending;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('تأكيد البريد الإلكتروني'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                AppPageHeader(
                  icon: Icons.mark_email_unread_rounded,
                  title: 'أكّد بريدك الإلكتروني',
                  subtitle:
                      'أدخل الرمز المكوّن من 6 أرقام الذي أرسلناه إلى $email. الرمز صالح لمدة 15 دقيقة.',
                ),
                const SizedBox(height: 20),
                if (_error != null) ...[
                  _Banner(message: _error!, color: AppTheme.danger),
                  const SizedBox(height: 14),
                ] else if (_info != null) ...[
                  _Banner(message: _info!, color: AppTheme.success),
                  const SizedBox(height: 14),
                ],
                Form(
                  key: _formKey,
                  child: TextFormField(
                    controller: _codeController,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center,
                    maxLength: 6,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onFieldSubmitted: (_) => busy ? null : _verify(),
                    style: const TextStyle(
                      fontSize: 24,
                      letterSpacing: 10,
                      fontWeight: FontWeight.w800,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'رمز التحقق',
                      counterText: '',
                      prefixIcon: Icon(Icons.pin_outlined),
                    ),
                    validator: (value) => (value ?? '').trim().length == 6
                        ? null
                        : 'الرمز مكوّن من 6 أرقام',
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 54,
                  child: ElevatedButton.icon(
                    onPressed: busy ? null : _verify,
                    icon: _isVerifying
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.check_circle_rounded),
                    label: Text(
                        _isVerifying ? 'جارٍ التحقق...' : 'تأكيد البريد'),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: _secondsLeft > 0 || busy ? null : _sendCode,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(_secondsLeft > 0
                      ? 'إعادة إرسال الرمز بعد $_secondsLeft ثانية'
                      : 'لم يصلك الرمز؟ أعد الإرسال'),
                ),
                TextButton(
                  onPressed: busy ? null : _signOut,
                  child: const Text('تسجيل الخروج واستخدام بريد آخر'),
                ),
                const SizedBox(height: 8),
                const Text(
                  'لم تجد الرسالة؟ تحقق من مجلد البريد غير المرغوب فيه (Spam).',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  final String message;
  final Color color;

  const _Banner({required this.message, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Text(
        message,
        style: TextStyle(
          color: color == AppTheme.success ? AppTheme.textDark : color,
          fontWeight: FontWeight.w700,
          height: 1.5,
        ),
      ),
    );
  }
}
