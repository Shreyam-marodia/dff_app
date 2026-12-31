import 'api_client.dart';
import 'auth_session.dart';
import 'auth_store.dart';

enum SessionRestoreStatus { restored, signedOut, reauthRequired, temporaryFailure }

class SessionRestoreResult {
  const SessionRestoreResult(this.status, {this.session, this.reason});

  final SessionRestoreStatus status;
  final AuthSession? session;
  final String? reason;
}

class SessionRestorer {
  SessionRestorer({required this.authStore, required this.apiClient, void Function(String)? log})
    : _log = log ?? ((_) {});

  final AuthStore authStore;
  final ApiClient apiClient;
  final void Function(String) _log;

  Future<SessionRestoreResult> restore() async {
    AuthSession? current;
    try {
      current = await authStore.load();
    } catch (error) {
      _log('session refresh failed: secure storage read error');
      return SessionRestoreResult(
        SessionRestoreStatus.temporaryFailure,
        reason: 'Secure storage is temporarily unavailable',
      );
    }
    if (current == null) return const SessionRestoreResult(SessionRestoreStatus.signedOut);
    if (!current.isExpired) {
      _log('session restored');
      return SessionRestoreResult(SessionRestoreStatus.restored, session: current);
    }
    try {
      final refreshed = await apiClient.refresh(current.refreshToken);
      await authStore.save(refreshed);
      _log('session restored');
      return SessionRestoreResult(SessionRestoreStatus.restored, session: refreshed);
    } on RefreshRejectedException catch (error) {
      await authStore.clear();
      _log('session cleared: refresh rejected ${error.statusCode}');
      return SessionRestoreResult(
        SessionRestoreStatus.reauthRequired,
        reason: error.message,
      );
    } catch (error) {
      _log('session refresh failed: $error');
      return SessionRestoreResult(
        SessionRestoreStatus.temporaryFailure,
        session: current,
        reason: error.toString(),
      );
    }
  }

}

class SessionRetryPolicy {
  static const delays = <Duration>[
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(minutes: 1),
    Duration(minutes: 5),
  ];

  int attempts = 0;

  Duration? nextDelay() {
    if (attempts >= 5) return null;
    final delay = delays[attempts < delays.length ? attempts : delays.length - 1];
    attempts++;
    return delay;
  }
}
