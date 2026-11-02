import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/models/api_models.dart';
import '../../../core/providers/api_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../packages/providers/package_provider.dart';
import '../../packages/screens/packages_screen.dart';
import '../providers/auth_provider.dart';
import 'login_screen.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  late Future<List<QuestionPackage>> _ownedFuture;
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    _ownedFuture = _loadOwned();
  }

  Future<List<QuestionPackage>> _loadOwned() async {
    final data = await ref.read(apiClientProvider).getOwnedPackages();
    return data
        .map((j) => QuestionPackage.fromJson(j as Map<String, dynamic>))
        .where((p) => !p.isFree)
        .toList();
  }

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? AppTheme.danger : AppTheme.success,
    ));
  }

  void _goToLogin() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Future<void> _editName(String currentName) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditNameDialog(initialName: currentName),
    );
    if (saved == true && mounted) _snack('تم تحديث الاسم.');
  }

  Future<void> _changePassword() async {
    final message = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _ChangePasswordSheet(),
    );
    if (message != null && mounted) _snack(message);
  }

  Future<void> _restore() async {
    setState(() => _restoring = true);
    await ref.read(packageProvider.notifier).restore();
    if (!mounted) return;
    final error = ref.read(packageProvider).error;
    setState(() {
      _restoring = false;
      _ownedFuture = _loadOwned();
    });
    _snack(error ?? 'تمت استعادة المشتريات.', error: error != null);
  }

  Future<void> _logout() async {
    if (!await confirmLogout(context)) return;
    await ref.read(authProvider.notifier).logout();
    if (mounted) _goToLogin();
  }

  Future<void> _deleteAccount() async {
    final deleted = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (deleted == true && mounted) {
      _snack('تم حذف حسابك نهائياً.');
      _goToLogin();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: const Text('الملف الشخصي')),
      body: user == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _ProfileHeader(user: user),
                    const SizedBox(height: 20),
                    const _SectionTitle('معلومات الحساب'),
                    _Card(children: [
                      ListTile(
                        leading: const Icon(Icons.badge_outlined,
                            color: AppTheme.primary),
                        title: const Text('الاسم'),
                        subtitle: Text(user.name),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: () => _editName(user.name),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.email_outlined,
                            color: AppTheme.primary),
                        title: const Text('البريد الإلكتروني'),
                        subtitle: Text(
                          user.email,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                        ),
                        trailing: const Tooltip(
                          message: 'لا يمكن تغيير البريد الإلكتروني حالياً',
                          child: Icon(Icons.lock_outline,
                              color: AppTheme.textMuted),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.password_rounded,
                            color: AppTheme.primary),
                        title: const Text('تغيير كلمة المرور'),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: _changePassword,
                      ),
                    ]),
                    const SizedBox(height: 20),
                    const _SectionTitle('حزمي'),
                    _Card(children: [
                      FutureBuilder<List<QuestionPackage>>(
                        future: _ownedFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState !=
                              ConnectionState.done) {
                            return const Padding(
                              padding: EdgeInsets.all(20),
                              child: Center(
                                  child: CircularProgressIndicator()),
                            );
                          }
                          if (snapshot.hasError) {
                            return const ListTile(
                              leading: Icon(Icons.error_outline,
                                  color: AppTheme.danger),
                              title: Text('تعذر تحميل الحزم.'),
                            );
                          }
                          final owned = snapshot.data ?? const [];
                          if (owned.isEmpty) {
                            return const ListTile(
                              leading: Icon(Icons.inventory_2_outlined,
                                  color: AppTheme.textMuted),
                              title: Text('لم تشترِ أي حزمة بعد.'),
                            );
                          }
                          return Column(children: [
                            for (final p in owned)
                              ListTile(
                                leading: const Icon(Icons.verified_rounded,
                                    color: AppTheme.success),
                                title: Text(p.title),
                                subtitle: Text([
                                  if (p.grade != null) p.grade!.name,
                                  if (p.subject != null) p.subject!.name,
                                  '${p.questionsCount} سؤال',
                                ].join(' · ')),
                              ),
                          ]);
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.storefront_outlined,
                            color: AppTheme.primary),
                        title: const Text('تصفح الحزم'),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => const PackagesScreen()),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: _restoring
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.restore_rounded,
                                color: AppTheme.primary),
                        title: const Text('استعادة المشتريات'),
                        subtitle: const Text(
                            'استخدمها إذا اشتريت حزمة من جهاز آخر'),
                        onTap: _restoring ? null : _restore,
                      ),
                    ]),
                    const SizedBox(height: 20),
                    _Card(children: [
                      ListTile(
                        leading: const Icon(Icons.logout_rounded,
                            color: AppTheme.textDark),
                        title: const Text('تسجيل الخروج'),
                        onTap: _logout,
                      ),
                    ]),
                    const SizedBox(height: 20),
                    if (user.role != 'admin')
                      _Card(children: [
                        ListTile(
                          leading: const Icon(Icons.delete_forever_outlined,
                              color: AppTheme.danger),
                          title: const Text(
                            'حذف الحساب',
                            style: TextStyle(color: AppTheme.danger),
                          ),
                          subtitle: const Text(
                              'حذف حسابك وبياناتك نهائياً من التطبيق'),
                          onTap: _deleteAccount,
                        ),
                      ]),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  final AuthUser user;

  const _ProfileHeader({required this.user});

  @override
  Widget build(BuildContext context) {
    final initial =
        user.name.trim().isEmpty ? '؟' : user.name.trim().characters.first;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.primary, AppTheme.primaryDark],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 32,
            backgroundColor: Colors.white.withValues(alpha: 0.22),
            child: Text(
              initial,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  user.email,
                  textDirection: TextDirection.ltr,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85)),
                ),
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    user.role == 'admin' ? 'مسؤول' : 'معلم',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: AppTheme.textMuted,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final List<Widget> children;

  const _Card({required this.children});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(children: children),
      ),
    );
  }
}

class _EditNameDialog extends ConsumerStatefulWidget {
  final String initialName;

  const _EditNameDialog({required this.initialName});

  @override
  ConsumerState<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends ConsumerState<_EditNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).updateName(_controller.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = AppError.message(e, fallback: 'تعذر حفظ الاسم.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تعديل الاسم'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _controller,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'الاسم'),
              validator: (v) => (v ?? '').trim().length < 2
                  ? 'الاسم قصير جداً'
                  : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppTheme.danger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ'),
        ),
      ],
    );
  }
}

class _ChangePasswordSheet extends ConsumerStatefulWidget {
  const _ChangePasswordSheet();

  @override
  ConsumerState<_ChangePasswordSheet> createState() =>
      _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends ConsumerState<_ChangePasswordSheet> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final message = await ref.read(apiClientProvider).changePassword(
            currentPassword: _current.text,
            newPassword: _new.text,
          );
      if (mounted) Navigator.of(context).pop(message);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error =
              AppError.message(e, fallback: 'تعذر تغيير كلمة المرور.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: 20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'تغيير كلمة المرور',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            const Text(
              'سيتم تسجيل خروجك من الأجهزة الأخرى بعد التغيير.',
              style: TextStyle(color: AppTheme.textMuted),
            ),
            const SizedBox(height: 16),
            if (_error != null) ...[
              Text(_error!, style: const TextStyle(color: AppTheme.danger)),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _current,
              obscureText: _obscure,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: 'كلمة المرور الحالية',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(
                      _obscure ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) =>
                  (v ?? '').isEmpty ? 'أدخل كلمة المرور الحالية' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _new,
              obscureText: _obscure,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'كلمة المرور الجديدة',
                prefixIcon: Icon(Icons.lock_reset_rounded),
              ),
              validator: (v) => (v ?? '').length < 8
                  ? 'كلمة المرور يجب أن تكون 8 أحرف على الأقل'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _confirm,
              obscureText: _obscure,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'تأكيد كلمة المرور الجديدة',
                prefixIcon: Icon(Icons.verified_user_outlined),
              ),
              validator: (v) =>
                  v != _new.text ? 'كلمة المرور غير متطابقة' : null,
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ كلمة المرور'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _deleting = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'أدخل كلمة المرور للتأكيد.');
      return;
    }
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).deleteAccount(_password.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _deleting = false;
          _error = AppError.message(e, fallback: 'تعذر حذف الحساب.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.warning_amber_rounded,
          color: AppTheme.danger, size: 36),
      title: const Text('حذف الحساب نهائياً'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'سيتم حذف حسابك وتحدياتك ونقاطك بشكل نهائي، ولا يمكن التراجع عن ذلك.\n\n'
            'الحزم التي اشتريتها مرتبطة بحساب المتجر (Apple أو Google)، ويمكنك استعادتها إذا أنشأت حساباً جديداً لاحقاً.',
            style: TextStyle(height: 1.5),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _password,
            obscureText: true,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'كلمة المرور للتأكيد',
              prefixIcon: Icon(Icons.lock_outline),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: AppTheme.danger)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _deleting ? null : () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
          onPressed: _deleting ? null : _delete,
          child: Text(_deleting ? 'جارٍ الحذف...' : 'حذف الحساب'),
        ),
      ],
    );
  }
}
