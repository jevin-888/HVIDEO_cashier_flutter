/// Stable diagnostics only; never include text, credentials or response bodies.
class SpeechFailure implements Exception {
  const SpeechFailure(this.code, {this.nativeCode, this.statusCode});
  final String code;
  final int? nativeCode;
  final int? statusCode;
}
