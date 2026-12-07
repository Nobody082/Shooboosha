import 'package:flutter_test/flutter_test.dart';
import 'package:shooboosha/core/utils/command_throttler.dart';
import 'package:shooboosha/core/utils/network_validator.dart';

void main() {
  group('NetworkValidator', () {
    test('accepts valid IPv4 addresses', () {
      expect(NetworkValidator.validateIp('192.168.4.1'), isNull);
      expect(NetworkValidator.validateIp(' 10.0.0.254 '), isNull);
      expect(NetworkValidator.validateIp('172.20.10.2'), isNull);
    });

    test('rejects malformed or out-of-range IPv4 addresses', () {
      expect(NetworkValidator.validateIp(''), isNotNull);
      expect(NetworkValidator.validateIp('192.168.4'), isNotNull);
      expect(NetworkValidator.validateIp('192.168.4.256'), isNotNull);
      expect(NetworkValidator.validateIp('192.168.04.1'), isNotNull);
      expect(NetworkValidator.validateIp('esp01.local'), isNotNull);
    });

    test('validates TCP port bounds 1..65535', () {
      expect(NetworkValidator.validatePort('8888'), isNull);
      expect(NetworkValidator.validatePort('80'), isNull);
      expect(NetworkValidator.validatePort('65535'), isNull);

      expect(NetworkValidator.validatePort('0'), isNotNull);
      expect(NetworkValidator.validatePort('65536'), isNotNull);
      expect(NetworkValidator.validatePort('-80'), isNotNull);
      expect(NetworkValidator.validatePort('abc'), isNotNull);
    });
  });

  group('CommandThrottler', () {
    test('fires leading edge immediately and coalesces trailing updates', () async {
      final throttler = CommandThrottler(
        interval: const Duration(milliseconds: 60),
      );
      final sent = <int>[];

      throttler.run(() => sent.add(10));
      throttler.run(() => sent.add(20));
      throttler.run(() => sent.add(30));

      // Leading call executed immediately
      expect(sent, [10]);

      await Future<void>.delayed(const Duration(milliseconds: 85));
      // Only latest trailing value (30) executed after cooldown
      expect(sent, [10, 30]);

      throttler.dispose();
    });

    test('cancel prevents pending trailing action from firing after STOP', () async {
      final throttler = CommandThrottler(
        interval: const Duration(milliseconds: 60),
      );
      final log = <String>[];

      throttler.run(() => log.add('M:10,50'));
      throttler.run(() => log.add('M:20,90'));

      // User releases joystick -> cancel throttler and send STOP
      throttler.cancel();
      log.add('S');

      await Future<void>.delayed(const Duration(milliseconds: 85));
      expect(log, ['M:10,50', 'S']);

      throttler.dispose();
    });
  });
}
