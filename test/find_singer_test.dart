import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/singer_provider.dart';
import 'package:noor/services/ytmusic_service.dart';

/// Finding the page of a singer by the name a song gives.

class _Music extends YtMusicService {
  _Music(this.found, [this.bio = '']);
  final List<String> found;
  final String bio;
  int pages = 0;
  @override
  Future<List<ArtistRef>> searchArtists(String query) async => [
        for (final (i, n) in found.indexed)
          ArtistRef(id: 'UCaaaaaaaaaaaaaaaaaaa$i', name: n)
      ];
  @override
  Future<ArtistPage> artist(String id) async {
    pages++;
    return ArtistPage(id: id, name: found.first, bio: bio);
  }
}

void main() {
  test('one who goes by a shorter name there, as their page says', () async {
    // The real answer of 29 December 2026.
    final m = _Music(['Diljit', 'Karan Aujla', 'Yo Yo Honey Singh'],
        'Diljit Dosanjh is an Indian-born American singer, actor');
    expect((await findSinger(m, 'Diljit Dosanjh'))?.name, 'Diljit');
  });

  test('somebody else with the same first name is not them', () async {
    final m = _Music(['Arjun', 'Arjun Kanungo'], 'Arjun is a British singer');
    expect(await findSinger(m, 'Arjun Nobody'), isNull);
  });

  test('a name that has nothing of it is not looked at further', () async {
    final m = _Music(['Anirudh Ravichander'], 'Arjun Nobody');
    expect(await findSinger(m, 'Arjun Nobody'), isNull);
    expect(m.pages, 0);
    expect(await findSinger(_Music([]), 'Speed Records'), isNull);
  });

  test('the same name needs no second question', () async {
    final m = _Music(['Arijit Singh']);
    expect((await findSinger(m, 'Arijit Singh'))?.name, 'Arijit Singh');
    expect(m.pages, 0);
  });
}
