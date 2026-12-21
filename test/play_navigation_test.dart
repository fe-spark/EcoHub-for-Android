import 'package:flutter_test/flutter_test.dart';
import 'package:ecohub_android/utils/play_navigation.dart';

void main() {
  test('isLocalFilmId only accepts positive mid', () {
    expect(PlayNavigation.isLocalFilmId('12'), isTrue);
    expect(PlayNavigation.isLocalFilmId('0'), isFalse);
    expect(PlayNavigation.isLocalFilmId(''), isFalse);
    expect(PlayNavigation.isLocalFilmId('src:99'), isFalse);
  });
}
