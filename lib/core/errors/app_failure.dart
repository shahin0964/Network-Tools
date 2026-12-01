/// Typed failure hierarchy for network, permission, timeout, and OS-restriction errors.
sealed class AppFailure implements Exception {
  const AppFailure(this.message, {this.detail});

  final String message;
  final String? detail;

  @override
  String toString() => detail == null ? message : '$message ($detail)';
}

final class NetworkFailure extends AppFailure {
  const NetworkFailure(super.message, {super.detail});
}

final class TimeoutFailure extends AppFailure {
  const TimeoutFailure(super.message, {super.detail});
}

final class PermissionFailure extends AppFailure {
  const PermissionFailure(super.message, {super.detail, this.isPermanentlyDenied = false});
  final bool isPermanentlyDenied;
}

final class UnsupportedFeatureFailure extends AppFailure {
  const UnsupportedFeatureFailure(super.message, {super.detail});
}

final class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message, {super.detail});
}

final class CancelledFailure extends AppFailure {
  const CancelledFailure([super.message = 'Operation cancelled by user']);
}
