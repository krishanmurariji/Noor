import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../providers/local_music_provider.dart';

final _ytId = RegExp(r'/vi(?:_webp)?/([A-Za-z0-9_-]{11})/');

/// The YouTube video id inside a thumbnail URL, or null.
String? youtubeIdOf(String url) => _ytId.firstMatch(url)?.group(1);

/// The sharpest version of a song's artwork.
///
/// YouTube search hands out `hqdefault` (480x360 with black bars above and
/// below the picture), which looks blurry and boxed when it fills a card.
/// This first asks for `maxresdefault` (1280x720, no bars). Not every video
/// has one; then it falls back to the given URL, zoomed just enough to cut
/// the black bars off.
class NoorArtwork extends StatelessWidget {
  const NoorArtwork({super.key, required this.url, this.fit = BoxFit.cover});

  final String url;
  final BoxFit fit;

  /// Tests and the README screenshot tool can supply pictures without the
  /// network. Returns null to fall back to the normal loading.
  @visibleForTesting
  static ImageProvider? Function(String url)? debugImageFor;

  /// The picture at [url] itself, to know when it has come.
  static ImageProvider providerFor(String url) =>
      debugImageFor?.call(url) ?? CachedNetworkImageProvider(url);

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return const SizedBox.expand();
    if (url.startsWith('localart://')) return _PhoneArt(url: url, fit: fit);
    final local = debugImageFor?.call(url);
    if (local != null) {
      return Image(
          image: local,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          filterQuality: FilterQuality.high);
    }
    final id = youtubeIdOf(url);
    final fallback =
        _image(url, letterboxed: id != null && !url.contains('maxres'));
    if (id == null || url.contains('maxresdefault')) return fallback;
    return CachedNetworkImage(
      imageUrl: 'https://i.ytimg.com/vi/$id/maxresdefault.jpg',
      fit: fit,
      filterQuality: FilterQuality.high,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, __) => fallback,
      errorWidget: (_, __, ___) => fallback,
    );
  }

  Widget _image(String u, {required bool letterboxed}) {
    final img = CachedNetworkImage(
      imageUrl: u,
      fit: fit,
      filterQuality: FilterQuality.high,
      fadeInDuration: const Duration(milliseconds: 200),
      errorWidget: (_, __, ___) => const SizedBox.expand(),
    );
    // 4:3 frames hold a 16:9 picture: scale by 4/3 to crop the bars.
    return letterboxed
        ? ClipRect(child: Transform.scale(scale: 4 / 3, child: img))
        : img;
  }
}

/// The picture so small that, drawn large, only its colours are left: what
/// stands softly behind a page. It costs nothing while the page moves, which a
/// real blur would.
class NoorSoftArtwork extends StatelessWidget {
  const NoorSoftArtwork(this.url, {super.key});
  final String url;

  static const _width = 20;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return const SizedBox.expand();
    if (url.startsWith('localart://')) {
      return _PhoneArt(url: url, fit: BoxFit.cover, width: _width);
    }
    final image = Image(
      image: ResizeImage(NoorArtwork.providerFor(url), width: _width),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      filterQuality: FilterQuality.high,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, now) => now
          ? child
          : AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              child: child),
      errorBuilder: (_, __, ___) => const SizedBox.expand(),
    );
    // Without the black bars, as above.
    return youtubeIdOf(url) != null && !url.contains('maxres')
        ? ClipRect(child: Transform.scale(scale: 4 / 3, child: image))
        : image;
  }
}

/// Album art of a song stored on the phone, read through MainActivity.
class _PhoneArt extends StatelessWidget {
  const _PhoneArt({required this.url, required this.fit, this.width});

  /// Read only this wide.
  final int? width;
  final String url;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: localArtwork(url),
        builder: (context, snap) {
          final bytes = snap.data;
          if (bytes == null || bytes.isEmpty) return const SizedBox.expand();
          return Image.memory(bytes,
              fit: fit,
              cacheWidth: width,
              filterQuality:
                  width == null ? FilterQuality.medium : FilterQuality.high,
              width: double.infinity,
              height: double.infinity,
              gaplessPlayback: true);
        },
      );
}
