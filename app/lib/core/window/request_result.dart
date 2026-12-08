import 'package:logging/logging.dart';

/// Handler settlement only; completion does not prove native presentation.
enum RequestStatus { completed, superseded, failed, disposed }

enum RequestFailure { handler, deadline, unavailable }

class RequestResult {
  const RequestResult(this.status, {this.requestId, this.failure});

  final RequestStatus status;

  /// Null when the owner declined an action before submitting it to the gate.
  final int? requestId;
  final RequestFailure? failure;

  bool get isCompleted => status == RequestStatus.completed;
}

/// Cooperative publication fence, not cancellation of underlying native work.
class RequestContext {
  RequestContext(this.requestId, this._canCommit);

  final int requestId;
  final bool Function() _canCommit;

  bool get isCurrent => _canCommit();
}

/// Preserves a typed outcome across an existing `Future<void>` service boundary.
class RequestSettlementException implements Exception {
  const RequestSettlementException(this.result);

  final RequestResult result;

  @override
  String toString() => 'Request settlement: ${result.status.name} '
      '(${result.failure?.name})';
}

/// Shared by awaited and fire-and-forget callers so expected failures stay visible.
Future<RequestResult> reportRequest(
    Future<RequestResult> pending, Logger log, String operation) async {
  final result = await pending;
  final message = '$operation request=${result.requestId} '
      'status=${result.status.name} failure=${result.failure?.name}';
  if (result.status == RequestStatus.failed) {
    log.warning(message);
  } else if (!result.isCompleted) {
    log.fine(message);
  }
  return result;
}
