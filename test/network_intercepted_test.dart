// A network that answers for YouTube with its own certificate (an office
// firewall, an antivirus "HTTPS scanning"): search says so plainly and does
// not retry, and suggestions stop asking on every key press.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/providers/search_suggestions_provider.dart';
import 'package:noor/services/youtube_search_service.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const _cert = HandshakeException(
    'Handshake error in client (OS Error: CERTIFICATE_VERIFY_FAILED: '
    'self signed certificate in certificate chain)');

class _Search implements SearchClient {
  int calls = 0;
  @override
  dynamic noSuchMethod(Invocation i) {
    calls++;
    return Future<VideoSearchList>.error(_cert);
  }
}

class _Yt implements YoutubeExplode {
  @override
  final _Search search = _Search();
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  test('the certificate error is recognised; others are not', () {
    expect(isIntercepted(_cert), isTrue);
    expect(isIntercepted(const SocketException('Failed host lookup')), isFalse);
    expect(isIntercepted(Exception('timeout')), isFalse);
  });

  test('search: one try, and a message that says what is wrong', () async {
    final yt = _Yt();
    final s = YoutubeSearchService(yt: yt);
    await expectLater(
        s.searchAll('kesariya'),
        throwsA(isA<SearchException>()
            .having((e) => e.message, 'message', kInterceptedMessage)));
    expect(yt.search.calls, 1);
  });

  test('suggestions: after one refusal, no more requests for a minute',
      () async {
    resetSuggestionPause();
    var asked = 0;
    final c = ProviderContainer(overrides: [
      suggestionFetcherProvider.overrideWithValue((q) async {
        asked++;
        throw _cert;
      }),
    ]);
    addTearDown(c.dispose);
    addTearDown(resetSuggestionPause);
    for (final q in ['k', 'ke', 'kes', 'kesa']) {
      final sub = c.listen(youtubeSuggestionsProvider(q), (_, __) {});
      expect(await c.read(youtubeSuggestionsProvider(q).future), isEmpty);
      sub.close();
    }
    expect(asked, 1);
  });
}
