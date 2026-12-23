import 'package:flutter_test/flutter_test.dart';
import 'package:yfme/core/core_api.dart';
import 'package:yfme/system/maps.dart';

void main() {
  const home = MapSpot(lat: 54.9743, lon: -1.6087, name: 'Home & away');
  const words = MapSpot(name: 'Grey’s Monument', address: 'Newcastle');

  test('the way there, in every maps app', () {
    expect(
      '${MapsApp.google.way(home)}',
      'https://www.google.com/maps/dir/?api=1&destination=54.9743%2C-1.6087',
    );
    final apple = MapsApp.apple.way(home);
    expect((apple.host, apple.path), ('maps.apple.com', '/directions'));
    // Older iPhones read only `daddr`.
    expect(apple.queryParameters, {'destination': '54.9743,-1.6087', 'daddr': '54.9743,-1.6087'});
    expect(MapsApp.waze.way(home).queryParameters, {'ll': '54.9743,-1.6087', 'navigate': 'yes'});
    expect(MapsApp.openStreetMap.way(home).queryParameters, {'to': '54.9743,-1.6087'});
    expect('${MapsApp.other.way(home)}', 'geo:0,0?q=54.9743,-1.6087(Home%20%26%20away)');
  });

  test('without a pin the maps look for the words', () {
    const said = 'Grey’s Monument, Newcastle';
    expect(MapsApp.google.way(words).queryParameters['destination'], said);
    expect(MapsApp.google.see(words).queryParameters['query'], said);
    expect(MapsApp.apple.see(words).queryParameters['q'], said);
    expect(MapsApp.waze.way(words).queryParameters['q'], said);
    expect(MapsApp.openStreetMap.way(words).queryParameters, {'query': said});
    expect(Uri.decodeFull('${MapsApp.other.see(words)}'), 'geo:0,0?q=$said');
  });

  test('a system offers only what it can open, its own first', () {
    expect(MapsApp.on(DeviceKind.iphone).first, MapsApp.apple);
    expect(MapsApp.on(DeviceKind.iphone), isNot(contains(MapsApp.other)));
    expect(MapsApp.on(DeviceKind.android).first, MapsApp.google);
    expect(MapsApp.on(DeviceKind.android), isNot(contains(MapsApp.apple)));
    expect(MapsApp.on(DeviceKind.windows), [MapsApp.google, MapsApp.apple, MapsApp.openStreetMap]);
  });

  test('what links and numbers say', () {
    void at(String text, double lat, double lon, [String name = '']) {
      final s = spotIn(text);
      expect(s, isNotNull, reason: text);
      expect((s!.lat, s.lon, s.name), (lat, lon, name), reason: text);
    }

    at('54.97, -1.61', 54.97, -1.61);
    at('54.97 -1.61', 54.97, -1.61);
    at('33.86° S, 151.21° E', -33.86, 151.21);
    at('geo:54.97,-1.61', 54.97, -1.61);
    at('geo:54.97,-1.61?z=17', 54.97, -1.61);
    at('geo:0,0?q=54.97,-1.61(The%20bench)', 54.97, -1.61, 'The bench');
    at('https://www.google.com/maps?q=54.97,-1.61', 54.97, -1.61);
    at('https://www.google.com/maps/@54.97,-1.61,15z', 54.97, -1.61);
    at(
      'https://www.google.com/maps/place/Grey%27s+Monument/@54.9,-1.6,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x0!8m2!3d54.9738!4d-1.6131',
      54.9738,
      -1.6131,
      "Grey's Monument",
    );
    at('https://www.google.co.uk/maps/search/?api=1&query=54.97%2C-1.61', 54.97, -1.61);
    at('https://maps.apple.com/?ll=54.97,-1.61&q=The%20bench', 54.97, -1.61, 'The bench');
    at('https://maps.apple.com/place?coordinate=54.97,-1.61&name=Home', 54.97, -1.61, 'Home');
    at('https://www.openstreetmap.org/?mlat=54.97&mlon=-1.61#map=17/1/2', 54.97, -1.61);
    at('https://www.openstreetmap.org/#map=17/54.97/-1.61', 54.97, -1.61);
    at('https://waze.com/ul?ll=54.97%2C-1.61&navigate=yes', 54.97, -1.61);
    at('Look here: https://maps.google.com/?q=54.97,-1.61', 54.97, -1.61);
  });

  test('what is no place stays none', () {
    for (final text in [
      '',
      'hello',
      '10:30',
      '91, 10',
      '54.97, 190',
      'https://example.com/?q=54.97,-1.61',
      'https://www.google.com/search?q=54.97,-1.61',
      'https://maps.app.goo.gl/abc',
      'https://www.google.com/maps/place/100%',
    ]) {
      final s = spotIn(text);
      expect(s == null || !s.hasPoint, isTrue, reason: text);
    }
    expect(isMapLink(Uri.parse('https://maps.app.goo.gl/abc')), isTrue);
    expect(isMapLink(Uri.parse('https://notgoogle.com/maps')), isFalse);
    expect(isMapLink(Uri.parse('https://www.google.com/search?q=x')), isFalse);
  });

  test('every link that yfme makes can be read back', () {
    for (final app in MapsApp.values) {
      final s = spotIn('${app.see(home)}');
      expect((s?.lat, s?.lon), (home.lat, home.lon), reason: app.label);
    }
  });
}
