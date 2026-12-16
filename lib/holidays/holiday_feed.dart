import 'dart:convert';
import 'dart:io';

import 'package:zt_recurrence/zt_recurrence.dart' show Holiday;

// The holiday calendars and their reading into days off are the core's
// (zt_recurrence: `HolidayFeed`, the same public Google Calendar feeds ZT
// Calendar offers, and `Holiday.parseAll`, with the same stored keys).
// Clock keeps only the download.
export 'package:zt_recurrence/zt_recurrence.dart' show Holiday, HolidayFeed;

/// A day as yyyy-MM-dd, as holidays are stored ([Holiday.dayOf]).
String dayString(DateTime d) => Holiday.dayOf(d);

/// Downloads a holiday calendar. Tests replace it.
typedef HolidayFetcher = Future<String> Function(Uri url);

Future<String> fetchHolidayFeed(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final request = await client.getUrl(url);
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: url);
    }
    return await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 30));
  } finally {
    client.close(force: true);
  }
}
