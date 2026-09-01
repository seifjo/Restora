/// ISIS MARKET — Application Exception Hierarchy
///
/// All business and infrastructure errors extend [AppException].
/// Each exception carries a user-friendly message and optional technical details.
library;

/// Base exception for all ISIS MARKET application errors.
sealed class AppException implements Exception {
  const AppException({
    required this.message,
    this.technicalMessage,
    this.originalError,
    this.stackTrace,
  });

  /// User-facing message (safe to display in UI).
  final String message;

  /// Developer-facing diagnostic info (logged, never shown to user).
  final String? technicalMessage;

  /// The original error that caused this exception, if any.
  final Object? originalError;

  /// Stack trace from the original error.
  final StackTrace? stackTrace;

  @override
  String toString() => '$runtimeType: $message'
      '${technicalMessage != null ? ' [$technicalMessage]' : ''}';
}

// ---------------------------------------------------------------------------
// Authentication Errors
// ---------------------------------------------------------------------------

class AuthException extends AppException {
  const AuthException({
    required super.message,
    super.technicalMessage,
    super.originalError,
    super.stackTrace,
  });
}

class InvalidCredentialsException extends AuthException {
  const InvalidCredentialsException({String? message})
      : super(message: message ?? 'Invalid email or password.');
}

class EmailNotFoundException extends AuthException {
  const EmailNotFoundException()
      : super(message: 'No account found with this email address.');
}

class WrongPasswordException extends AuthException {
  const WrongPasswordException()
      : super(message: 'Incorrect password. Please try again.');
}

class SessionExpiredException extends AuthException {
  const SessionExpiredException()
      : super(message: 'Your session has expired. Please log in again.');
}

class UserDisabledException extends AuthException {
  const UserDisabledException()
      : super(
          message:
              'This account has been disabled. Please contact your manager or restaurant owner.',
        );
}

class AccountSuspendedException extends AuthException {
  const AccountSuspendedException()
      : super(
          message:
              'This account has been suspended. Please contact your manager or restaurant owner.',
        );
}

class UnauthorizedException extends AuthException {
  const UnauthorizedException({String? action})
      : super(
          message: action != null
              ? 'You do not have permission to $action.'
              : 'You do not have permission to perform this action.',
        );
}

// ---------------------------------------------------------------------------
// Database Errors
// ---------------------------------------------------------------------------

class DatabaseException extends AppException {
  const DatabaseException({
    required super.message,
    super.technicalMessage,
    super.originalError,
    super.stackTrace,
  });
}

class TransactionFailedException extends DatabaseException {
  const TransactionFailedException({
    String? details,
  }) : super(
          message: 'Operation failed. No data was changed.',
          technicalMessage: details,
        );
}

class MigrationException extends DatabaseException {
  const MigrationException({
    required int fromVersion,
    required int toVersion,
    String? details,
  }) : super(
          message: 'Database migration failed. Please contact support.',
          technicalMessage:
              'Migration from v$fromVersion to v$toVersion failed: $details',
        );
}

// ---------------------------------------------------------------------------
// Network / Sync Errors
// ---------------------------------------------------------------------------

class NetworkException extends AppException {
  const NetworkException({
    required super.message,
    super.technicalMessage,
    super.originalError,
    super.stackTrace,
  });
}

class NoInternetException extends NetworkException {
  const NoInternetException()
      : super(
          message: 'No internet connection. Working offline.',
        );
}

class SyncException extends AppException {
  const SyncException({
    required super.message,
    super.technicalMessage,
    super.originalError,
    super.stackTrace,
  });
}

class SyncConflictException extends SyncException {
  const SyncConflictException({
    required String entity,
    required String entityId,
    String? details,
  }) : super(
          message: 'Sync conflict detected for $entity.',
          technicalMessage: 'Conflict on $entity#$entityId: $details',
        );
}

// ---------------------------------------------------------------------------
// Printing Errors
// ---------------------------------------------------------------------------

class PrintException extends AppException {
  const PrintException({
    required super.message,
    super.technicalMessage,
    super.originalError,
    super.stackTrace,
  });
}

class PrinterOfflineException extends PrintException {
  const PrinterOfflineException({String? printerName})
      : super(
          message: printerName != null
              ? 'Printer "$printerName" is offline. The order is saved and will print when the printer is available.'
              : 'Printer is offline. The order is saved and will print when the printer is available.',
        );
}

// ---------------------------------------------------------------------------
// Backup / Restore Errors
// ---------------------------------------------------------------------------

class BackupException extends AppException {
  const BackupException({
    required super.message,
    super.technicalMessage,
    super.originalError,
    super.stackTrace,
  });
}

class RestoreException extends AppException {
  const RestoreException({
    required super.message,
    super.technicalMessage,
    super.originalError,
    super.stackTrace,
  });
}

class InvalidBackupException extends RestoreException {
  const InvalidBackupException()
      : super(
          message: 'The selected backup is invalid or corrupted.',
        );
}

// ---------------------------------------------------------------------------
// Validation Errors
// ---------------------------------------------------------------------------

class ValidationException extends AppException {
  const ValidationException({
    required super.message,
    this.fieldErrors = const {},
  });

  /// Map of field name → error message for form validation.
  final Map<String, String> fieldErrors;
}

// ---------------------------------------------------------------------------
// Permission Errors
// ---------------------------------------------------------------------------

class PermissionDeniedException extends AppException {
  const PermissionDeniedException({
    required String permission,
  }) : super(
          message: 'Permission denied: $permission',
        );
}

// ---------------------------------------------------------------------------
// Shift Errors
// ---------------------------------------------------------------------------

class ShiftException extends AppException {
  const ShiftException({
    required super.message,
    super.technicalMessage,
    super.originalError,
    super.stackTrace,
  });
}

class NoActiveShiftException extends ShiftException {
  const NoActiveShiftException()
      : super(message: 'No active shift. Please open a shift first.');
}

class ShiftAlreadyOpenException extends ShiftException {
  const ShiftAlreadyOpenException()
      : super(message: 'A shift is already open on this device.');
}
