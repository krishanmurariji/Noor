import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_log.dart';
import '../services/ytmusic_service.dart';

const _kDone = 'noor_welcome_done';
const _kLanguages = 'noor_languages';

/// Everything that is somebody's library. Any of it there: they use Noor
/// already and never see the Welcome, also when it cannot be read any more.
const _kLibrary = [
  'nebula_liked',
  'nebula_playlists',
  'nebula_history',
  'noor_last_played',
  'noor_saved_singers',
  'noor_saved_albums',
  'noor_listening',
];

/// Whether the Welcome shows. Null until the phone was asked.
final welcomeProvider = StateNotifierProvider<WelcomeNotifier, bool?>(
    (ref) => WelcomeNotifier()..load());

class WelcomeNotifier extends StateNotifier<bool?> {
  WelcomeNotifier() : super(null);

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (p.get(_kDone) == true) return _set(false);
      final known = _kLibrary.any((k) {
        final v = p.get(k);
        return v != null && v != '' && v != '[]' && v != '{}';
      });
      if (known) await p.setBool(_kDone, true);
      _set(!known);
    } catch (e) {
      // Never stand between someone and their music.
      nlog('[N] welcome skipped: $e');
      _set(false);
    }
  }

  void _set(bool show) {
    if (mounted) state = show;
  }

  /// It was seen, or skipped. It does not come again.
  Future<void> done() async {
    _set(false);
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kDone, true);
  }
}

/// A language that can be chosen, and who to begin with in it.
enum NoorLanguage {
  hindi('Hindi', ['Arijit Singh', 'Shreya Ghoshal']),
  punjabi('Punjabi', ['Diljit Dosanjh', 'Karan Aujla']),
  english('English', ['Ed Sheeran', 'Taylor Swift']),
  tamil('Tamil', ['Anirudh Ravichander', 'Sid Sriram']),
  telugu('Telugu', ['Devi Sri Prasad', 'Sid Sriram']),
  bengali('Bengali', ['Anupam Roy', 'Shreya Ghoshal']),
  urdu('Urdu', ['Atif Aslam', 'Nusrat Fateh Ali Khan']);

  const NoorLanguage(this.label, this.singers);
  final String label;

  /// Names in [kWelcomeSingers].
  final List<String> singers;
}

final languagesProvider =
    StateNotifierProvider<LanguagesNotifier, List<NoorLanguage>>(
        (ref) => LanguagesNotifier());

class LanguagesNotifier extends StateNotifier<List<NoorLanguage>> {
  LanguagesNotifier() : super(const []) {
    loaded = _load();
  }
  late final Future<void> loaded;

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final names = p.get(_kLanguages);
    if (!mounted || names is! List) return;
    state = [
      for (final l in NoorLanguage.values)
        if (names.contains(l.name)) l
    ];
  }

  Future<void> set(List<NoorLanguage> languages) async {
    state = languages;
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_kLanguages, [for (final l in languages) l.name]);
  }
}

/// Singers well known in [languages], one of each language in turn.
List<ArtistRef> singersOf(List<NoorLanguage> languages) => [
      for (final n in {
        for (var i = 0; i < 2; i++)
          for (final l in languages) l.singers[i]
      })
        kWelcomeSingers.firstWhere((s) => s.name == n)
    ];

ArtistRef _s(String name, String id, String host, String photo) => ArtistRef(
    id: id,
    name: name,
    photoUrl: 'https://$host.googleusercontent.com/$photo=w120-h120-p-l90-rj');

/// Who can be picked in the Welcome, in the order of the design. With the ids
/// of their pages on YouTube Music (looked up 2026-12-29), so picking works at
/// once and without internet. A photo that is gone shows as an empty shape.
final kWelcomeSingers = List<ArtistRef>.unmodifiable([
  _s('AP Dhillon', 'UCQmNiXx378nooDuZPA2fTAg', 'lh3',
      'yJh1MZL2FvtJz3YeDAUhTRpfdUSwdotWw8XmB_An-4coKiVG4pDpUGRAPV7ooqmzBP4HAWrtjPyAfI4'),
  _s('Shreya Ghoshal', 'UCrC-7fsdTCYeaRBpwA6j-Eg', 'yt3',
      'PgINZNe0qVxgMSXKG5vF82bNN4WCC12zgWsz9I7OLs4CLF9Cn0Vxq7Xc1ToupnzXrCv0nKfe3VM'),
  _s('Diljit Dosanjh', 'UCJ2m-WpROlZCiZZID9r7NSQ', 'yt3',
      '7EYXXMXY594V8y4sZT2aawmdKgDAGTu5jNm9C-HpR3jY9cZJ0NMxS__nZKBdWZ1PUpJPjc2BAA'),
  _s('Jubin Nautiyal', 'UCdWuR07og626xwU93eSCh9A', 'yt3',
      '4Jd9XSimz29-o12oJKUmgfTx3otHBHlTy0jb3Ace4ti2bz8Nuo59IeneNlM9EKRQXNRpLwk6YoEuNQ'),
  _s('Shubh', 'UCDoxhZGShhNvN4Bc3nWZptg', 'lh3',
      'xGLCqdWB64eQARHXZdE4ut8VkNK7UnkrRKmQ4Bnx5ksOSmXctLUiEzjd4fh48EdpslwA219yNJnKU3k'),
  _s('Karan Aujla', 'UCSmK5WX5U4gdtebWjoL81og', 'lh3',
      'k7sgqqcV5VScaMZtTmS8W_tfouLVBpgyJII0epYE2Vjw1-zzhGgUCV51aHxZn6cmZKKJgUfNlIVpZg'),
  _s('Atif Aslam', 'UCVGomUS__PL0c4jDXa0QwXA', 'yt3',
      'ykJkyILKum4B2oudDxjnf5WNenWWZAp-WEz0_CHp4cu0VnqB2-uaNDylItqC68WLXV62rdHDun-ahbg'),
  _s('Arijit Singh', 'UCDxKh1gFWeYsqePvgVzmPoQ', 'lh3',
      'W_yOqnKSDYyeVOY_AsXhuAtb6rW3vCL3GtJ9DA1GxWOrJfyeSOqzvTv_TkFHijdkVPXWutASBlRFPg'),
  _s('Ed Sheeran', 'UClmXPfaYhXOYsNn_QUyheWQ', 'lh3',
      'jQoBIAS6JjFGpcqQY1M_Mh3AasOvFENCdVRxkgax1a0K6qiq7AgE3MbJ6Jtt-Jndcarvoawmrg66KTny'),
  _s('The Weeknd', 'UClYV6hHlupm_S_ObS1W-DYw', 'lh3',
      'U-SAmNOu4TynE818gLCfKsuHZ0U5YNEtO9mrjSI9WCCKERs98LzrCal5kajBBTQNwdcisoB2Bn-pHp4'),
  _s('Anirudh Ravichander', 'UCbRSywya_rl8YS15Lo9ttsA', 'lh3',
      'wBG4jypwBcEGHd-qSbM2_4B46WPEhlOCjusCOEkxdnsoIC4WLS9LmFARZsE854pB-vAEYlsp4x2yiHE'),
  _s('Guru Randhawa', 'UCuZiySVHbRuhCme46tGTOkw', 'lh3',
      'NtUzmOcbzePCdm5RoN0-tNy53NuPSjpIQS6YdrhPkRxwjOaZVNujYMv9OmDqT6zTUvc-rpciIiqLcUs'),
  _s('Sonu Nigam', 'UCsC4u-BJAd4OX1hJXtwXSOQ', 'yt3',
      'iWH_XSIO8yZvIqz8vxkwC9BjzGM4giAhR69Z6LZ0t8Rp79ASNFVwpwHZWOyyo94B_jsXl8HtFueMgMA'),
  _s('Neha Kakkar', 'UCsmm-jjSLILh12mZ2aR6Qrg', 'lh3',
      'fV2lMYLeaJc9jxta-eXfwHhvfQHCk9c6HgTVw8MqiGasI-kZQ8qbkuHnrTcXIhzkfmwGfMxwFbI-4CU'),
  _s('Taylor Swift', 'UCPC0L1d253x-KuMNwa05TpA', 'yt3',
      'RCpTA6EXJQyjVFDosWOKa2SMmqkua_lA9mHPDWWciLwgqpZLz-k8rXWRF_367trrQ7up9BUwCbk6kRk'),
  _s('Anupam Roy', 'UCahH3l5sz429SqebyK5ZCbA', 'yt3',
      'it8qNm9PPJKW6o_2C7C89xgGhkbA101ibbkMeQuDNW6uEfZp7dH8eAu1w1QCMZlfRxiuGo86SQ'),
  _s('Sid Sriram', 'UC7_KgmSrwM247k2lnh5GhHw', 'yt3',
      'Ip35qauI_vMztXkJ3Wd6etvLwiyRrHIGvDyKK3714vyWMBx1ogHxPxkA8ohPnOLyy68wzEVBblPmsHHU'),
  _s('Nusrat Fateh Ali Khan', 'UCAf1OyXA-KNvekQAkkln5kg', 'lh3',
      'ThHK5bB7G7InCqprycbDRGOsuziqcZqiQAXfCCTpdTXZHwEHFa5dXoWE9ui-Q4bbNgusJLLF1IdgPp-_'),
  _s('A. R. Rahman', 'UCtJe0RYzgPddQXKtWduxz_w', 'yt3',
      'vHMOuDn8gr3SW9Pm8yFgmtYzM5kj4ayng5HKRjW0OyjG9mPK923XMVtTZTt4NUG_1aemWNLSQ27zjtA'),
  _s('Devi Sri Prasad', 'UCwHleA-qNWiMl05mwTDbuWA', 'yt3',
      'Jn3s6U5foBczx3HoJuiVN6euF7QRB1b8rsp3lecxZ7EwumQ-27E_iR2uu8fJV0H6cctb74s5nut_dhM'),
]);
