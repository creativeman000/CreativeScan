/// Typed application failure hierarchy with privacy-safe user messages.
///
/// Failures must never include document contents, OCR text, image bytes,
/// passwords, OAuth tokens, or encryption keys.
sealed class AppFailure implements Exception {
  const AppFailure(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() =>
      '$runtimeType(code: ${code ?? 'none'}, message: $message)';
}

final class DatabaseFailure extends AppFailure {
  const DatabaseFailure(super.message, {super.code});
}

final class StorageFailure extends AppFailure {
  const StorageFailure(super.message, {super.code});
}

final class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message, {super.code});
}

final class PermissionFailure extends AppFailure {
  const PermissionFailure(super.message, {super.code});
}

final class PrivacyConsentRequiredFailure extends AppFailure {
  const PrivacyConsentRequiredFailure(super.message, {super.code});
}

final class CryptoFailure extends AppFailure {
  const CryptoFailure(super.message, {super.code});
}
