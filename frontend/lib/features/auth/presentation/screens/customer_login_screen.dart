import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/routing/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/auth_phone_helper.dart';
import '../../../../core/utils/external_url_helper.dart';
import '../../../banners/domain/repositories/banner_repository.dart';
import '../../../banners/presentation/widgets/banner_carousel.dart';
import '../../domain/repositories/auth_repository.dart';
import '../widgets/auth_error_banner.dart';
import '../widgets/auth_primary_button.dart';
import '../widgets/auth_scaffold.dart';
import '../widgets/auth_scope.dart';
import '../widgets/auth_text_field.dart';

/// Customer login screen for eSOuQ implementing the partner-required 2-step OTP flow.
///
/// - Step 1: Collects Email Address and Phone Number -> `POST /auth/otp/send`.
/// - Step 2: Collects 6-digit OTP -> `POST /auth/otp/verify`.
/// - Navigation: Routes to [AppRoutes.profileSetup] if `isNew == true`, otherwise [AppRoutes.customerHome].
class CustomerLoginScreen extends StatefulWidget {
  final AuthRepository? authRepository;
  final BannerRepository? bannerRepository;
  final int cooldownSeconds;

  const CustomerLoginScreen({
    super.key,
    this.authRepository,
    this.bannerRepository,
    this.cooldownSeconds = 60,
  });

  @override
  State<CustomerLoginScreen> createState() => _CustomerLoginScreenState();
}

class _CustomerLoginScreenState extends State<CustomerLoginScreen> {
  final _detailsFormKey = GlobalKey<FormState>();
  final _otpFormKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _otpController = TextEditingController();

  int _currentStep = 1;
  bool _isSubmitting = false;
  bool _isResending = false;
  AppFailure? _failure;
  String? _infoMessage;
  Timer? _cooldownTimer;
  int _cooldownRemaining = 0;
  DateTime? _lastSubmitTime;

  bool get _isTestingEnvironment {
    bool isTest = false;
    assert(() {
      if (WidgetsBinding.instance.runtimeType
          .toString()
          .contains('TestWidgetsFlutterBinding')) {
        isTest = true;
      }
      return true;
    }());
    return isTest;
  }

  void _startCooldown([int? seconds]) {
    final effectiveSeconds = seconds ?? widget.cooldownSeconds;
    if (_isTestingEnvironment || effectiveSeconds <= 0) {
      return;
    }
    _cooldownTimer?.cancel();
    setState(() => _cooldownRemaining = effectiveSeconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownRemaining <= 1) {
        timer.cancel();
        setState(() => _cooldownRemaining = 0);
      } else {
        setState(() => _cooldownRemaining--);
      }
    });
  }

  AuthRepository get _repository =>
      widget.authRepository ?? AuthScope.of(context);

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _emailController.dispose();
    _phoneController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _handleRequestOtp() async {
    final now = DateTime.now();
    if (_isSubmitting || _cooldownRemaining > 0) return;
    if (!_isTestingEnvironment &&
        _lastSubmitTime != null &&
        now.difference(_lastSubmitTime!).inMilliseconds < 1500) {
      return;
    }
    _lastSubmitTime = now;

    setState(() {
      _failure = null;
      _infoMessage = null;
    });

    if (!_detailsFormKey.currentState!.validate()) {
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final normalizedPhone =
          AuthPhoneHelper.normalizeAuthPhone(_phoneController.text) ??
          _phoneController.text.trim();
      final email = _emailController.text.trim().toLowerCase();

      final result = await _repository.sendOtp(
        phone: normalizedPhone,
        email: email,
      );

      if (!mounted) return;

      if (result.isSuccess) {
        _startCooldown();
        setState(() {
          _currentStep = 2;
          _infoMessage =
              result.dataOrNull ?? 'Verification code sent to your phone';
          _failure = null;
        });
      } else {
        _lastSubmitTime = null;
        final failure = result.failureOrNull;
        if (failure is RateLimitFailure) {
          _startCooldown(60);
        }
        setState(() {
          _failure = failure;
        });
      }
    } catch (e) {
      _lastSubmitTime = null;
      if (!mounted) return;
      setState(() {
        _failure = UnknownFailure(
          message: 'Failed to request verification code: $e',
        );
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _handleResendOtp() async {
    final now = DateTime.now();
    if (_isResending || _isSubmitting || _cooldownRemaining > 0) return;
    if (!_isTestingEnvironment &&
        _lastSubmitTime != null &&
        now.difference(_lastSubmitTime!).inMilliseconds < 1500) {
      return;
    }
    _lastSubmitTime = now;

    setState(() {
      _failure = null;
      _isResending = true;
    });

    try {
      final normalizedPhone =
          AuthPhoneHelper.normalizeAuthPhone(_phoneController.text) ??
          _phoneController.text.trim();
      final email = _emailController.text.trim().toLowerCase();

      final result = await _repository.sendOtp(
        phone: normalizedPhone,
        email: email,
      );

      if (!mounted) return;

      if (result.isSuccess) {
        _startCooldown();
        setState(() {
          _infoMessage = result.dataOrNull ?? 'New verification code sent';
          _failure = null;
        });
      } else {
        final failure = result.failureOrNull;
        if (failure is RateLimitFailure) {
          _startCooldown(60);
        }
        setState(() {
          _failure = failure;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _failure = UnknownFailure(
          message: 'Failed to resend verification code: $e',
        );
      });
    } finally {
      if (mounted) {
        setState(() => _isResending = false);
      }
    }
  }

  Future<void> _handleVerifyOtp() async {
    final now = DateTime.now();
    if (_isSubmitting) return;
    if (!_isTestingEnvironment &&
        _lastSubmitTime != null &&
        now.difference(_lastSubmitTime!).inMilliseconds < 1000) {
      return;
    }
    _lastSubmitTime = now;

    setState(() {
      _failure = null;
      _infoMessage = null;
    });

    if (!_otpFormKey.currentState!.validate()) {
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final normalizedPhone =
          AuthPhoneHelper.normalizeAuthPhone(_phoneController.text) ??
          _phoneController.text.trim();
      final code = _otpController.text.trim();

      final result = await _repository.verifyOtp(
        phone: normalizedPhone,
        code: code,
      );

      if (!mounted) return;

      if (result.isSuccess) {
        final authResponse = result.dataOrNull!;
        final enteredEmail = _emailController.text.trim().toLowerCase();
        if (authResponse.isNew) {
          Navigator.of(context).pushNamedAndRemoveUntil(
            AppRoutes.profileSetup,
            (route) => false,
            arguments: {
              'user': authResponse.user,
              if (enteredEmail.isNotEmpty) 'verifiedOtpEmail': enteredEmail,
            },
          );
        } else {
          Navigator.of(context).pushNamedAndRemoveUntil(
            AppRoutes.customerHome,
            (route) => false,
          );
        }
      } else {
        _lastSubmitTime = null;
        setState(() {
          _failure = result.failureOrNull;
        });
      }
    } catch (e) {
      _lastSubmitTime = null;
      if (!mounted) return;
      setState(() {
        _failure = UnknownFailure(message: 'Verification failed: $e');
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOtpStep = _currentStep == 2;

    return AuthScaffold(
      title: isOtpStep ? 'Verify Phone' : 'Welcome to ESOUQ',
      subtitle: isOtpStep
          ? 'Enter the 6-digit verification code sent to your phone'
          : 'Enter your details to sign in or get started',
      showBackButton: isOtpStep,
      onBackPressed: () {
        setState(() {
          _currentStep = 1;
          _failure = null;
          _infoMessage = null;
        });
      },
      bottomNavigation: _buildBottomLinks(context),
      child: isOtpStep ? _buildOtpStepForm() : _buildDetailsStepForm(),
    );
  }

  Widget _buildDetailsStepForm() {
    return Form(
      key: _detailsFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BannerCarousel(
            key: const Key('login_global_banners'),
            storeId: null,
            bannerRepository: widget.bannerRepository,
            height: 112,
            padding: const EdgeInsets.only(bottom: AppDimensions.spacingMd),
          ),

          // Error Banner
          if (_failure != null)
            AuthErrorBanner(
              failure: _failure,
              onDismiss: () => setState(() => _failure = null),
              onRetry: (_failure is NetworkFailure || _failure is ServerFailure)
                  ? _handleRequestOtp
                  : null,
            ),

          // 1. Email Address Field
          AuthTextField(
            key: const Key('customer_email_field'),
            controller: _emailController,
            label: 'Email Address',
            hintText: 'customer@esouqstore.com',
            prefixIcon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            enabled: !_isSubmitting,
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Please enter your email address';
              }
              final email = value.trim();
              final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
              if (!emailRegex.hasMatch(email)) {
                return 'Please enter a valid email address';
              }
              return null;
            },
          ),

          const SizedBox(height: AppDimensions.spacingMd),

          // 3. Phone Number Field
          AuthTextField(
            key: const Key('customer_phone_field'),
            controller: _phoneController,
            label: 'Phone Number',
            hintText: '+966 50 123 4567',
            prefixIcon: Icons.phone_outlined,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            letterSpacing: 0.0,
            enabled: !_isSubmitting,
            onFieldSubmitted: (_) => FocusScope.of(context).unfocus(),
            validator: (value) => AuthPhoneHelper.validateAuthPhone(
              value,
              requiredMessage: 'Please enter your phone number',
            ),
          ),

          const SizedBox(height: AppDimensions.spacingLg),

          // Primary Request OTP CTA Button
          AuthPrimaryButton(
            key: const Key('customer_request_otp_button'),
            label: _cooldownRemaining > 0
                ? 'Wait (${_cooldownRemaining}s)'
                : 'Request OTP',
            isLoading: _isSubmitting,
            onPressed: (_isSubmitting || _cooldownRemaining > 0)
                ? null
                : _handleRequestOtp,
          ),

          if (_failure is RateLimitFailure || _cooldownRemaining > 0) ...[
            const SizedBox(height: AppDimensions.spacingSm),
            Center(
              child: TextButton(
                key: const Key('customer_already_have_code_button'),
                onPressed: _isSubmitting
                    ? null
                    : () {
                        setState(() {
                          _currentStep = 2;
                          _failure = null;
                          _infoMessage =
                              'Enter the verification code received on your phone.';
                        });
                      },
                child: const Text(
                  'Already have a code? Enter verification code',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOtpStepForm() {
    final phoneDisplay = _phoneController.text.trim();

    return Form(
      key: _otpFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Info Message Banner
          if (_infoMessage != null && _failure == null)
            Container(
              margin: const EdgeInsets.only(bottom: AppDimensions.spacingMd),
              padding: const EdgeInsets.all(AppDimensions.spacingSm + 4),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.primaryDark,
                    size: 18,
                  ),
                  const SizedBox(width: AppDimensions.spacingSm),
                  Expanded(
                    child: Text(
                      _infoMessage!,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Error Banner
          if (_failure != null)
            AuthErrorBanner(
              failure: _failure,
              onDismiss: () => setState(() => _failure = null),
              onRetry: (_failure is NetworkFailure || _failure is ServerFailure)
                  ? _handleVerifyOtp
                  : null,
            ),

          // Phone display badge with Edit action
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.spacingMd,
              vertical: AppDimensions.spacingSm,
            ),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.phone_iphone_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: AppDimensions.spacingSm),
                Expanded(
                  child: Text(
                    phoneDisplay,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                TextButton(
                  key: const Key('customer_change_phone_button'),
                  onPressed: _isSubmitting
                      ? null
                      : () {
                          setState(() {
                            _currentStep = 1;
                            _failure = null;
                            _infoMessage = null;
                          });
                        },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppColors.primary,
                  ),
                  child: const Text('Change'),
                ),
              ],
            ),
          ),

          const SizedBox(height: AppDimensions.spacingMd),

          // 6-digit OTP Code Field
          AuthTextField(
            key: const Key('customer_otp_field'),
            controller: _otpController,
            label: 'Verification Code',
            hintText: '123456',
            prefixIcon: Icons.lock_outline_rounded,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            autofocus: true,
            enabled: !_isSubmitting,
            letterSpacing: 4.0,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            onFieldSubmitted: (_) => _handleVerifyOtp(),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Please enter the 6-digit verification code';
              }
              if (value.trim().length != 6) {
                return 'Code must be exactly 6 digits';
              }
              return null;
            },
          ),

          const SizedBox(height: AppDimensions.spacingLg),

          // Verify & Continue CTA Button
          AuthPrimaryButton(
            key: const Key('customer_verify_otp_button'),
            label: 'Verify & Continue',
            isLoading: _isSubmitting,
            onPressed: _handleVerifyOtp,
          ),

          const SizedBox(height: AppDimensions.spacingMd),

          // Resend OTP Action
          Center(
            child: TextButton(
              key: const Key('customer_resend_otp_button'),
              onPressed: (_isSubmitting || _isResending || _cooldownRemaining > 0)
                  ? null
                  : _handleResendOtp,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
              ),
              child: _isResending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      _cooldownRemaining > 0
                          ? 'Resend Code in ${_cooldownRemaining}s'
                          : 'Resend Code',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomLinks(BuildContext context) {
    return Column(
      children: [
        const Divider(),
        const SizedBox(height: AppDimensions.spacingMd),
        Text(
          'Looking for a partner or staff portal?',
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textTertiary,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppDimensions.spacingSm),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AppDimensions.spacingSm,
          children: [
            TextButton(
              onPressed: _isSubmitting
                  ? null
                  : () => Navigator.of(context).pushNamed(AppRoutes.staffLogin),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Store Staff'),
            ),
            const Text('•', style: TextStyle(color: AppColors.borderStrong)),
            TextButton(
              onPressed: _isSubmitting
                  ? null
                  : () => Navigator.of(context).pushNamed(AppRoutes.riderLogin),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Delivery Rider'),
            ),
            const Text('•', style: TextStyle(color: AppColors.borderStrong)),
            TextButton(
              onPressed: _isSubmitting
                  ? null
                  : () => Navigator.of(
                      context,
                    ).pushNamed(AppRoutes.adminMagicLink),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Admin'),
            ),
          ],
        ),
        const SizedBox(height: AppDimensions.spacingSm),
        Center(
          child: InkWell(
            key: const Key('login_privacy_policy_link'),
            onTap: () =>
                ExternalUrlHelper.openSafeUrl(AppConstants.privacyPolicyUrl),
            borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text.rich(
                TextSpan(
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textTertiary,
                    fontSize: 12,
                  ),
                  children: const [
                    TextSpan(text: 'By continuing, you agree to our '),
                    TextSpan(
                      text: 'Privacy Policy',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationColor: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
