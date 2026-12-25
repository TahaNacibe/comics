class ResponseBlock {
  final bool success;
  final String message;
  final String error;
  final Object? paylaod;

  ResponseBlock({required this.success, this.message = '', this.error = '', this.paylaod});
}
