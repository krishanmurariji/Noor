"""Saves real YouTube Music answers (artist search, artist page, the artist's
song list and its next page, one album) as test fixtures. Printed to the log
gzipped + base64, one line each: FIXTURE <name> <data>."""
import base64
import gzip
import json
import sys
import urllib.request

MUSIC = 'https://music.youtube.com/youtubei/v1/'
CTX = {'client': {'clientName': 'WEB_REMIX',
                  'clientVersion': '1.20241120.01.00', 'hl': 'en', 'gl': 'IN'}}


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


def dump(name, data):
    raw = gzip.compress(json.dumps(data, separators=(',', ':')).encode())
    print('FIXTURE', name, base64.b64encode(raw).decode())


q = sys.argv[1]
s = post('search', {'query': q, 'params': 'EgWKAQIgAWoKEAkQChAFEAMQBA=='})
dump('artist_search', s)
artist = [b for b in walk(s, 'browseId') if b.startswith('UC')][0]
page = post('browse', {'browseId': artist})
dump('artist_page', page)
vl = [b for b in walk(page, 'browseId') if b.startswith('VL')][0]
songs = post('browse', {'browseId': vl})
dump('artist_songs', songs)
tok = [c['token'] for c in walk(songs, 'continuationCommand')]
if tok:
    dump('artist_songs_more', post('browse', {'continuation': tok[0]}))
album = [b for b in walk(page, 'browseId') if b.startswith('MPREb')][0]
dump('album', post('browse', {'browseId': album}))
# A plain (not artist-only) search for the singer-card decision.
dump('search_all', post('search', {'query': q}))
# Album search (to find a song's album by name), e.g. "Mohabbat Si Zamaana Si
# Sandeep Aulakh".
if len(sys.argv) > 2:
    dump('album_search',
         post('search', {'query': sys.argv[2],
                         'params': 'EgWKAQIYAWoKEAkQChAFEAMQBA=='}))
