// The numbers in the song details are shown in full: "Jul 2022", not
// "Jul 20…" (only the small label beside a number may give way).
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noor/models/song.dart';
import 'package:noor/services/song_details.dart';
import 'package:noor/widgets/song_info_sheet.dart';

const song = Song(
    videoId: 'abcdefghijk',
    title: 'Kesariya',
    artist: 'Arijit Singh',
    thumbnailUrl: '');

void main() {
  for (final width in [320.0, 360.0, 411.0]) {
    for (final scale in [1.0, 1.3]) {
      for (final full in [false, true]) {
        testWidgets(
            '${width.toInt()} wide, text ${scale}x, '
            '${full ? 'all four numbers' : 'date and length only'}', (t) async {
          t.view.physicalSize = Size(width, 800);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          await t.pumpWidget(ProviderScope(
            overrides: [
              songDetailsProvider.overrideWith((ref, id) async => SongDetails(
                    videoId: id,
                    channel: 'Sony Music India',
                    views: full ? 612000000 : null,
                    likes: full ? 4100000 : null,
                    published: DateTime(2022, 7, 17),
                    duration: const Duration(minutes: 4, seconds: 28),
                  )),
            ],
            child: MaterialApp(
              builder: (c, child) => MediaQuery(
                  data: MediaQuery.of(c)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () => showSongInfo(context, song),
                      child: const Text('open')),
                ),
              ),
            ),
          ));
          await t.tap(find.text('open'));
          for (var i = 0; i < 14; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          for (final label in [
            'released',
            'length',
            if (full) ...['views', 'likes']
          ]) {
            final f = find.byKey(ValueKey('stat-$label'));
            expect(f, findsOneWidget, reason: label);
            final p = t.renderObject<RenderParagraph>(f);
            final needed = (TextPainter(
                    text: p.text,
                    textDirection: TextDirection.ltr,
                    textScaler: p.textScaler)
                  ..layout())
                .width;
            expect(p.size.width, greaterThanOrEqualTo(needed - 0.5),
                reason: '"${p.text.toPlainText()}" ($label) is cut short');
          }
          expect(find.text('Jul 2022'), findsOneWidget);
          expect(t.takeException(), isNull);
        });
      }
    }
  }
}
