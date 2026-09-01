import 'package:flutter_test/flutter_test.dart';
import 'package:support_center/config.dart';

void main() {
  group('formatDurationSeconds', () {
    test('renders seconds, minutes and hours', () {
      expect(formatDurationSeconds(0), '—');
      expect(formatDurationSeconds(42), '42s');
      expect(formatDurationSeconds(90), '1m 30s');
      expect(formatDurationSeconds(600), '10m');
      expect(formatDurationSeconds(3600), '1h');
      expect(formatDurationSeconds(5400), '1h 30m');
    });
  });

  group('friendlyError', () {
    test('maps network failures to the offline message', () {
      expect(
        friendlyError(Exception('SocketException: failed host lookup')),
        kOfflineMessage,
      );
    });

    test('maps bad credentials to a readable message', () {
      expect(
        friendlyError(Exception('Invalid login credentials')),
        'Wrong email or password.',
      );
    });

    test('surfaces the agent-permission message from the backend', () {
      expect(
        friendlyError(Exception('Not a support agent')),
        'This account is not registered as a support agent.',
      );
    });
  });
}
