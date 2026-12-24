import 'package:flutter_test/flutter_test.dart';
import 'package:washgo/order_stage_timeline.dart';

void main() {
  test('formats order timestamps as local HH:mm', () {
    final expected = DateTime.parse('2026-01-02T03:04:00Z').toLocal();

    expect(
      formatOrderTime('2026-01-02T03:04:00Z'),
      '${expected.hour.toString().padLeft(2, '0')}:'
      '${expected.minute.toString().padLeft(2, '0')}',
    );
  });

  test('returns null for unavailable or invalid timestamps', () {
    expect(formatOrderTime(null), isNull);
    expect(formatOrderTime('not-a-timestamp'), isNull);
  });
}
