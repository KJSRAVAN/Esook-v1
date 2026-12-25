import 'package:flutter/material.dart';

import '../../../../core/error/failures.dart';
import '../../../../core/routing/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/repositories/auth_repository.dart';

/// Shows the mandatory account-deletion confirmation dialog and executes
/// `DELETE /users/me` via [authRepository].
///
/// Clears session state and routes to [AppRoutes.login] only after the server
/// confirms deletion. Maps `DRIVER_HAS_ACTIVE_DELIVERY` and other failures to
/// clear user-facing messages.
Future<bool> showDeleteAccountFlow(
  BuildContext context, {
  required AuthRepository authRepository,
  VoidCallback? onDeletedBeforeNavigate,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => AlertDialog(
      key: const Key('delete_account_dialog'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.delete_forever_rounded, color: AppColors.error, size: 24),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Delete Account',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Before you delete your account, please review the following:',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
          ),
          SizedBox(height: 10),
          Text('• Your personal information will be removed or anonymized.'),
          SizedBox(height: 6),
          Text(
            '• Historical order records will be retained for accounting and compliance.',
          ),
          SizedBox(height: 6),
          Text(
            '• This action is permanent and cannot be undone.',
            style: TextStyle(
              color: AppColors.error,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('delete_account_cancel_btn'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('delete_account_confirm_btn'),
          onPressed: () => Navigator.of(ctx).pop(true),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.error,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text('Delete Permanently'),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) return false;

  final result = await authRepository.deleteAccount();
  if (!context.mounted) return false;

  if (result.isSuccess) {
    onDeletedBeforeNavigate?.call();
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);
    return true;
  }

  final failure = result.failureOrNull;
  final message = _friendlyDeleteErrorMessage(failure);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: AppColors.error,
    ),
  );
  return false;
}

String _friendlyDeleteErrorMessage(AppFailure? failure) {
  if (failure == null) {
    return 'Unable to delete your account right now. Please try again.';
  }
  final raw = failure.message;
  if (raw.contains('DRIVER_HAS_ACTIVE_DELIVERY')) {
    return 'You cannot delete your account while an active delivery is in progress. Please complete or cancel the delivery first.';
  }
  if (failure is UnauthorizedFailure) {
    return 'Your session has expired. Please sign in again to delete your account.';
  }
  if (failure is NetworkFailure) {
    return 'Network error while deleting your account. Please check your connection and try again.';
  }
  return raw.isNotEmpty
      ? raw
      : 'Unable to delete your account right now. Please try again.';
}
