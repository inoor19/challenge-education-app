import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/providers/api_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';

/// Two steps on one screen: (1) email → server sends a 6-digit code,
/// (2) code + new password → password is reset, user goes back to login.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  final String initialEmail;

  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  static const _resendCooldown = 60;

  final _emailFormKey = GlobalKey<FormState>();
  final _resetFormKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _codeSent = false;
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _error;
  String? _info;
  int _secondsLeft = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail.trim());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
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
    if (!_emailFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final message = await ref
          .read(apiClientProvider)
          .requestPasswordResetCode(_emailController.text.trim());
      if (!mounted) return;
      setState(() {
        _codeSent = true;
        _info = message;
      });
      _startCooldown();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppError.message(
            e,
            fallback: 'تعذر إرسال الرمز. حاول مجدداً.',
          ));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _resetPassword() async {
    if (!_resetFormKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final message = await ref.read(apiClientProvider).resetPassword(
            email: _emailController.text.trim(),
            code: _codeController.text.trim(),
            password: _passwordController.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: AppTheme.success),
      );
      Navigator.of(context).pop(_emailController.text.trim());
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppError.message(
            e,
            fallback: 'تعذر تغيير كلمة المرور. حاول مجدداً.',
          ));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: const Text('نسيت كلمة المرور')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                AppPageHeader(
                  icon: _codeSent
                      ? Icons.mark_email_read_rounded
                      : Icons.lock_reset_rounded,
                  title: _codeSent ? 'أدخل الرمز' : 'استعادة كلمة المرور',
                  subtitle: _codeSent
                      ? 'أرسلنا رمزاً من 6 أرقام إلى ${_emailController.text.trim()}. الرمز صالح لمدة 15 دقيقة.'
                      : 'أدخل بريدك الإلكتروني المسجل وسنرسل لك رمزاً لتعيين كلمة مرور جديدة.',
                ),
                const SizedBox(height: 20),
                if (_error != null) ...[
                  _Banner(message: _error!, color: AppTheme.danger),
                  const SizedBox(height: 14),
                ],
                if (_codeSent && _info != null && _error == null) ...[
                  _Banner(message: _info!, color: AppTheme.success),
                  const SizedBox(height: 14),
                ],
                _codeSent ? _buildResetForm() : _buildEmailForm(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmailForm() {
    return Form(
      key: _emailFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _isLoading ? null : _sendCode(),
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني',
              prefixIcon: Icon(Icons.email_outlined),
            ),
            validator: (value) {
              final email = value?.trim() ?? '';
              if (email.isEmpty) return 'يرجى إدخال البريد الإلكتروني';
              if (!email.contains('@') || !email.contains('.')) {
                return 'البريد الإلكتروني غير صحيح';
              }
              return null;
            },
          ),
          const SizedBox(height: 20),
          _PrimaryButton(
            label: 'إرسال الرمز',
            icon: Icons.send_rounded,
            isLoading: _isLoading,
            onPressed: _sendCode,
          ),
        ],
      ),
    );
  }

  Widget _buildResetForm() {
    return Form(
      key: _resetFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _codeController,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            maxLength: 6,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
          const SizedBox(height: 16),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            textDirection: TextDirection.ltr,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'كلمة المرور الجديدة',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                icon: Icon(_obscurePassword
                    ? Icons.visibility_off
                    : Icons.visibility),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: (value) => (value ?? '').length < 8
                ? 'كلمة المرور يجب أن تكون 8 أحرف على الأقل'
                : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _confirmController,
            obscureText: _obscurePassword,
            textDirection: TextDirection.ltr,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _isLoading ? null : _resetPassword(),
            decoration: const InputDecoration(
              labelText: 'تأكيد كلمة المرور الجديدة',
              prefixIcon: Icon(Icons.verified_user_outlined),
            ),
            validator: (value) => value != _passwordController.text
                ? 'كلمة المرور غير متطابقة'
                : null,
          ),
          const SizedBox(height: 20),
          _PrimaryButton(
            label: 'تغيير كلمة المرور',
            icon: Icons.check_circle_rounded,
            isLoading: _isLoading,
            onPressed: _resetPassword,
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _secondsLeft > 0 || _isLoading ? null : _sendCode,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(_secondsLeft > 0
                ? 'إعادة إرسال الرمز بعد $_secondsLeft ثانية'
                : 'لم يصلك الرمز؟ أعد الإرسال'),
          ),
          TextButton(
            onPressed: _isLoading
                ? null
                : () => setState(() {
                      _codeSent = false;
                      _error = null;
                      _codeController.clear();
                    }),
            child: const Text('تغيير البريد الإلكتروني'),
          ),
          const SizedBox(height: 8),
          const Text(
            'لم تجد الرسالة؟ تحقق من مجلد البريد غير المرغوب فيه (Spam).',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isLoading;
  final VoidCallback onPressed;

  const _PrimaryButton({
    required this.label,
    required this.icon,
    required this.isLoading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: ElevatedButton.icon(
        onPressed: isLoading ? null : onPressed,
        icon: isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : Icon(icon),
        label: Text(isLoading ? 'جارٍ المعالجة...' : label),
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
