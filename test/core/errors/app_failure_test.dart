import 'package:flutter_test/flutter_test.dart';
import 'package:network_tools/core/errors/app_failure.dart';

void main() {
  test('AppFailure formats message with and without detail', () {
    const f1 = NetworkFailure('Offline');
    const f2 = TimeoutFailure('Timed out', detail: '2000ms');
    const f3 = PermissionFailure('Denied', isPermanentlyDenied: true);

    expect(f1.toString(), 'Offline');
    expect(f2.toString(), 'Timed out (2000ms)');
    expect(f3.isPermanentlyDenied, isTrue);
  });
}
