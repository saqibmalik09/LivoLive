import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/l10n/l10n_ext.dart';
import 'package:sk_live/core/providers/auth_provider.dart';
import 'package:sk_live/core/router/app_router.dart';
import 'package:sk_live/core/services/auth_service.dart';
import 'package:sk_live/core/theme/app_colors.dart';
import 'package:sk_live/core/widgets/animated_background.dart';
import 'package:sk_live/features/auth/presentation/widgets/login_form_widgets.dart';
import 'package:sk_live/l10n/app_localizations.dart';

const _emailIconAsset = 'assets/auth/email.webp';
const _idIconAsset = 'assets/auth/id.webp';
const _googleIconAsset = 'assets/auth/google.webp';

/// Blocking welcome overlay when the live session is gone.
/// Back is swallowed. The only way out is signing in again.
class SessionExpiredGate extends ConsumerWidget {
  const SessionExpiredGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expired = ref.watch(authSessionExpiredProvider);
    final router = ref.watch(AppRouter.routerProvider);

    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final path = router.routerDelegate.currentConfiguration.uri.path;
        final onOtp = path == AppRouter.otp;
        final showModal = expired && !onOtp;

        return Stack(
          fit: StackFit.expand,
          children: [child, if (showModal) const SessionExpiredWelcomeModal()],
        );
      },
    );
  }
}

class SessionExpiredWelcomeModal extends ConsumerStatefulWidget {
  const SessionExpiredWelcomeModal({super.key});

  @override
  ConsumerState<SessionExpiredWelcomeModal> createState() =>
      _SessionExpiredWelcomeModalState();
}

class _SessionExpiredWelcomeModalState
    extends ConsumerState<SessionExpiredWelcomeModal> {
  final _idController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _showForm = false;
  bool _obscurePassword = true;
  bool _privacyAccepted = false;
  bool _highlightPrivacy = false;
  String? _error;

  @override
  void dispose() {
    _idController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool _isEmail(String value) {
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);
  }

  bool _ensurePrivacyAccepted() {
    if (_privacyAccepted) {
      if (_highlightPrivacy) setState(() => _highlightPrivacy = false);
      return true;
    }
    setState(() => _highlightPrivacy = true);
    return false;
  }

  Future<void> _loginWithGoogle() async {
    if (!_ensurePrivacyAccepted()) return;
    setState(() => _error = null);
    final success = await ref
        .read(authControllerProvider.notifier)
        .signInWithGoogle();
    if (!mounted || success) return;
    final authState = ref.read(authControllerProvider);
    setState(() {
      _error = authState is AsyncError
          ? AuthService.mapAuthError(authState.error)
          : 'Login failed. Please try again.';
    });
  }

  Future<void> _loginWithPassword() async {
    if (!_ensurePrivacyAccepted()) return;
    final id = _idController.text.trim();
    final password = _passwordController.text;
    if (id.isEmpty) {
      setState(() => _error = context.l10n.auth_enterId);
      return;
    }
    if (!_isEmail(id)) {
      setState(
        () => _error = 'For phone login, use "Login with verification code"',
      );
      return;
    }
    if (password.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters');
      return;
    }

    setState(() => _error = null);
    final success = await ref
        .read(authControllerProvider.notifier)
        .signInWithEmail(email: id, password: password);
    if (!mounted || success) return;
    final authState = ref.read(authControllerProvider);
    setState(() {
      _error = authState is AsyncError
          ? AuthService.mapAuthError(authState.error)
          : 'Login failed. Please try again.';
    });
  }

  Future<void> _loginWithVerificationCode() async {
    if (!_ensurePrivacyAccepted()) return;
    final id = _idController.text.trim();
    if (id.isEmpty) {
      setState(() => _error = 'Please enter your phone number');
      return;
    }
    if (_isEmail(id)) {
      setState(() => _error = 'Use email login for email accounts');
      return;
    }

    setState(() => _error = null);
    final success = await ref.read(authControllerProvider.notifier).sendOtp(id);
    if (!mounted) return;
    if (success) {
      ref.read(AppRouter.routerProvider).push(AppRouter.otp, extra: id);
      return;
    }
    final authState = ref.read(authControllerProvider);
    setState(() {
      _error = authState is AsyncError
          ? AuthService.mapAuthError(authState.error)
          : 'Could not send verification code';
    });
  }

  void _openForm() {
    if (!_ensurePrivacyAccepted()) return;
    setState(() {
      _showForm = true;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final reason = ref.watch(authSessionExpireReasonProvider);
    final isLoading = ref.watch(authControllerProvider) is AsyncLoading;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final body = reason == AuthSessionExpireReason.otherDevice
        ? l10n.auth_sessionExpiredOtherDevice
        : l10n.auth_sessionExpiredBody;

    return PopScope(
      canPop: false,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Material(
          color: Colors.transparent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const AnimatedBackground(
                images: [
                  'assets/auth/login_slide_1.jpg',
                  'assets/auth/login_slide_2.webp',
                  'assets/auth/login_slide_3.webp',
                ],
              ),
              ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                  child: Container(
                    color: AppColors.primaryDeep.withValues(alpha: 0.55),
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomInset),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.55),
                            width: 1.4,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primaryDark.withValues(
                                alpha: 0.28,
                              ),
                              blurRadius: 28,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
                          child: _showForm
                              ? _buildForm(l10n, isLoading)
                              : _buildWelcome(l10n, body, isLoading),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (isLoading)
                ColoredBox(
                  color: Colors.black.withValues(alpha: 0.35),
                  child: const Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWelcome(AppLocalizations l10n, String body, bool isLoading) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ShaderMask(
          shaderCallback: (bounds) =>
              AppColors.goldGradient.createShader(bounds),
          child: const Text(
            'LIVO',
            style: TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          l10n.auth_sessionExpiredTitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          body,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 14,
            height: 1.35,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(text: _error!),
        ],
        if (!_privacyAccepted && _highlightPrivacy) ...[
          const SizedBox(height: 12),
          _ErrorBanner(text: l10n.auth_acceptTermsSnack),
        ],
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: isLoading ? null : _loginWithGoogle,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black87,
              elevation: 0,
              side: const BorderSide(color: AppColors.border, width: 1.2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset(
                  _googleIconAsset,
                  width: 22,
                  height: 22,
                  fit: BoxFit.contain,
                ),
                const SizedBox(width: 10),
                Text(
                  l10n.auth_continueWithGoogle,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _LoginCircle(
              asset: _emailIconAsset,
              onTap: isLoading ? null : _openForm,
            ),
            const SizedBox(width: 28),
            _LoginCircle(
              asset: _idIconAsset,
              onTap: isLoading ? null : _openForm,
            ),
          ],
        ),
        const SizedBox(height: 18),
        _PrivacyRow(
          accepted: _privacyAccepted,
          highlight: _highlightPrivacy,
          onToggle: () => setState(() {
            _privacyAccepted = !_privacyAccepted;
            if (_privacyAccepted) _highlightPrivacy = false;
          }),
        ),
      ],
    );
  }

  Widget _buildForm(AppLocalizations l10n, bool isLoading) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            onPressed: isLoading
                ? null
                : () => setState(() {
                    _showForm = false;
                    _error = null;
                  }),
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            color: AppColors.textPrimary,
          ),
        ),
        Text(
          l10n.auth_sessionExpiredTitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 16),
        LoginFieldLabel('ID'),
        LoginPillTextField(
          controller: _idController,
          hintText: l10n.auth_sessionExpiredIdHint,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 14),
        LoginFieldLabel(l10n.auth_sessionExpiredPasswordHint),
        LoginPillTextField(
          controller: _passwordController,
          hintText: l10n.auth_sessionExpiredPasswordHint,
          obscureText: _obscurePassword,
          suffixIcon: IconButton(
            icon: Icon(
              _obscurePassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              color: AppColors.textHint,
              size: 20,
            ),
            onPressed: () =>
                setState(() => _obscurePassword = !_obscurePassword),
          ),
          onSubmitted: (_) => _loginWithPassword(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(text: _error!),
        ],
        const SizedBox(height: 18),
        LoginPrimaryButton(
          label: l10n.auth_sessionExpiredSignIn,
          onPressed: isLoading ? null : _loginWithPassword,
        ),
        const LoginOrDivider(),
        LoginOutlineButton(
          label: l10n.auth_loginWithCode,
          onPressed: isLoading ? null : _loginWithVerificationCode,
        ),
      ],
    );
  }
}

class _LoginCircle extends StatelessWidget {
  const _LoginCircle({required this.asset, required this.onTap});

  final String asset;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Ink(
          width: 68,
          height: 68,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: AppColors.goldGradient,
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.35),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Image.asset(asset, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}

class _PrivacyRow extends StatelessWidget {
  const _PrivacyRow({
    required this.accepted,
    required this.highlight,
    required this.onToggle,
  });

  final bool accepted;
  final bool highlight;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: highlight
            ? Border.all(color: AppColors.borderError, width: 1.4)
            : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onToggle,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 22,
              height: 22,
              margin: const EdgeInsets.only(top: 1),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accepted ? AppColors.accent : Colors.transparent,
                border: Border.all(color: AppColors.accent, width: 2),
              ),
              child: accepted
                  ? const Icon(Icons.check, size: 14, color: Colors.white)
                  : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${l10n.auth_agreePrefix}${l10n.auth_termsOfService}${l10n.auth_and}${l10n.auth_privacyPolicy}',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.errorLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: AppColors.error,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
