Uri bookingComSearchUri({
  required String stageName,
  required String country,
  required DateTime currentDate,
}) {
  final checkIn = DateTime(
    currentDate.year,
    currentDate.month,
    currentDate.day,
  );
  final checkOut = checkIn.add(const Duration(days: 1));

  final destinationCountry = country.trim();
  if (destinationCountry.isEmpty) {
    throw ArgumentError.value(
      country,
      'country',
      'A trail country is required',
    );
  }
  final name = stageName.trim().replaceAll(RegExp(r'\s+'), ' ');
  // Verified country-specific destinations avoid Booking's ambiguous name
  // matching (Pafos Airport -> Vietnam; Tsada -> the golf club).
  // https://www.booking.com/airport/cy/pfo.html
  // https://www.booking.com/city/cy/tsadha.en-gb.html
  final path = destinationCountry.toLowerCase() == 'cyprus'
      ? switch (name.toLowerCase()) {
          'pafos airport' ||
          'paphos airport' ||
          'pafos international airport' ||
          'paphos international airport' => '/airport/cy/pfo.html',
          'tsada' || 'tsadha' => '/city/cy/tsadha.html',
          _ => '/searchresults.html',
        }
      : '/searchresults.html';
  return Uri.https('www.booking.com', path, {
    if (path == '/searchresults.html') 'ss': '$name, $destinationCountry',
    'checkin': _bookingDate(checkIn),
    'checkout': _bookingDate(checkOut),
  });
}

String _bookingDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
