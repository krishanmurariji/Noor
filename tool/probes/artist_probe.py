"""Can Noor show a singer's page with all their songs? Asks YouTube Music
the way its own web app does, for a few artists, and prints what comes back.
Run by .github/workflows/artist-probe.yml (YouTube is reachable from CI)."""
import json
import sys
import urllib.request

MUSIC = 'https://music.youtube.com/youtubei/v1/'
CTX = {'client': {'clientName': 'WEB_REMIX',
                  'clientVersion': '1.20241120.01.00', 'hl': 'en', 'gl': 'IN'}}
ARTISTS_ONLY = 'EgWKAQIgAWoKEAkQChAFEAMQBA=='


def post(path, body):
    req = urllib.request.Request(
        MUSIC + path + '?prettyPrint=false',
        json.dumps({'context': CTX, **body}).encode(),
        {'Content-Type': 'application/json', 'User-Agent': 'Mozilla/5.0',
         'Origin': 'https://music.youtube.com'})
    return json.load(urllib.request.urlopen(req, timeout=20))


def walk(o, key, out=None):
    out = [] if out is None else out
    if isinstance(o, dict):
        for k, v in o.items():
            if k == key:
                out.append(v)
            walk(v, key, out)
    elif isinstance(o, list):
        for v in o:
            walk(v, key, out)
    return out


def text(o):
    return ''.join(r.get('text', '') for r in walk(o, 'runs')[0]) if walk(o, 'runs') else ''


def probe(name):
    print(f'\n=== {name}')
    s = post('search', {'query': name, 'params': ARTISTS_ONLY})
    hits = []
    for item in walk(s, 'musicResponsiveListItemRenderer'):
        ids = [b for b in walk(item, 'browseId') if b.startswith('UC')]
        if ids:
            hits.append((text(item.get('flexColumns', [{}])[0]), ids[0]))
    print('artist search:', hits[:3])
    if not hits:
        return
    page = post('browse', {'browseId': hits[0][1]})
    head = walk(page, 'musicImmersiveHeaderRenderer') or walk(page, 'musicVisualHeaderRenderer')
    if head:
        h = head[0]
        print('header:', text(h.get('title', {})), '| photo:', bool(walk(h, 'thumbnails')),
              '| about:', len(text(h.get('description', {}))), 'chars')
    songs_list = None
    for shelf in walk(page, 'musicShelfRenderer') + walk(page, 'musicCarouselShelfRenderer'):
        title = text(shelf.get('title') or shelf.get('header') or {})
        n = len(shelf.get('contents', []))
        print(f'  shelf "{title}": {n} items')
        if title.lower() in ('songs', 'top songs') and songs_list is None:
            vl = [b for b in walk(shelf, 'browseId') if b.startswith('VL')]
            songs_list = vl[0] if vl else None
    if not songs_list:
        print('no "all songs" list')
        return
    p = post('browse', {'browseId': songs_list})
    ids = list(dict.fromkeys(walk(p, 'videoId')))
    pages = 1
    while pages < 40:
        tokens = [c['token'] for c in walk(p, 'continuationCommand')] or \
                 [c['continuation'] for c in walk(p, 'nextContinuationData')]
        if not tokens:
            break
        p = post('browse', {'continuation': tokens[0]})
        new = [v for v in dict.fromkeys(walk(p, 'videoId')) if v not in ids]
        if not new:
            break
        ids += new
        pages += 1
    print(f'ALL SONGS: {len(ids)} songs over {pages} page(s); first: {ids[:3]}')


def main():
    ok = 0
    for a in sys.argv[1:]:
        try:
            probe(a)
            ok += 1
        except Exception as e:  # keep going: one artist failing is a result too
            print('FAILED:', repr(e))
    print(f'\n{ok}/{len(sys.argv) - 1} artists answered')


main()
