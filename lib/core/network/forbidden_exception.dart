/// A readable response the client must refuse: for example a session whose
/// role this app does not serve. `guardResult` turns it into
/// `ForbiddenFailure`.
class ForbiddenException implements Exception {
  const ForbiddenException(this.message);

  final String message;

  @override
  String toString() => 'ForbiddenException: $message';
}
