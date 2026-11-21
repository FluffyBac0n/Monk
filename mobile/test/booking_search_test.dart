import 'package:flutter_test/flutter_test.dart';
import 'package:eurotrex/features/accommodation/domain/booking_search.dart';

void main() {
  test('builds a Booking.com stage search for tonight', () {
    final uri = bookingComSearchUri(
      country: 'Cyprus',
      stageName: '  Troodos Square  ',
      currentDate: DateTime(2026, 8, 14, 23, 45),
    );

    expect(uri.scheme, 'https');
    expect(uri.host, 'www.booking.com');
    expect(uri.path, '/searchresults.html');
    expect(uri.queryParameters['ss'], 'Troodos Square, Cyprus');
    expect(uri.queryParameters['checkin'], '2026-08-14');
    expect(uri.queryParameters['checkout'], '2026-08-15');
  });

  for (final stage in [
    'Pafos Airport',
    'Paphos Airport',
    'Paphos International Airport',
    'Tsada',
    'Tsadha',
  ]) {
    test('$stage resolves to its exact Cyprus destination', () {
      final uri = bookingComSearchUri(
        stageName: stage,
        country: 'Cyprus',
        currentDate: DateTime(2026, 11, 21),
      );
      expect(
        uri.path,
        stage.startsWith('T') ? '/city/cy/tsadha.html' : '/airport/cy/pfo.html',
      );
      expect(uri.queryParameters.containsKey('ss'), isFalse);
      expect(uri.queryParameters['checkin'], '2026-11-21');
      expect(uri.queryParameters['checkout'], '2026-11-22');
    });
  }

  test(
    'uses the selected trail country, without applying Cyprus aliases elsewhere',
    () {
      final uri = bookingComSearchUri(
        stageName: 'Tsada',
        country: 'Greece',
        currentDate: DateTime(2026, 11, 21),
      );
      expect(uri.path, '/searchresults.html');
      expect(uri.queryParameters['ss'], 'Tsada, Greece');
    },
  );

  test('rejects a search without a known country', () {
    expect(
      () => bookingComSearchUri(
        stageName: 'Airport',
        country: ' ',
        currentDate: DateTime(2026, 11, 21),
      ),
      throwsArgumentError,
    );
  });

  test('advances checkout correctly across a year boundary', () {
    final uri = bookingComSearchUri(
      country: 'Cyprus',
      stageName: 'Pafos Airport',
      currentDate: DateTime(2026, 12, 31),
    );

    expect(uri.queryParameters['checkin'], '2026-12-31');
    expect(uri.queryParameters['checkout'], '2027-01-01');
  });
}
