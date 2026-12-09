import json, urllib.request
Q = [("Kesariya", "Arijit Singh", "Kesariya Brahmastra official"),
     ("Tum Hi Ho", "Arijit Singh", "Tum Hi Ho Aashiqui 2 official video"),
     ("Khuda Jaane", "KK, Shilpa Rao", "Khuda Jaane Bachna Ae Haseeno full song"),
     ("Channa Mereya", "Arijit Singh", "Channa Mereya Ae Dil Hai Mushkil official"),
     ("Yaaron", "KK", "Yaaron KK official video"),
     ("Raataan Lambiyan", "Jubin Nautiyal, Asees Kaur", "Raataan Lambiyan Shershaah official"),
     ("Apna Bana Le", "Arijit Singh", "Apna Bana Le Bhediya official"),
     ("Kun Faya Kun", "A.R. Rahman, Javed Ali", "Kun Faya Kun Rockstar full video"),
     ("Zara Sa", "KK", "Zara Sa Jannat full song"),
     ("Heeriye", "Jasleen Royal, Arijit Singh", "Heeriye official video Jasleen Royal"),
     ("Tera Ban Jaunga", "Akhil Sachdeva, Tulsi Kumar", "Tera Ban Jaunga Kabir Singh official"),
     ("Pehla Nasha", "Udit Narayan, Sadhana Sargam", "Pehla Nasha Jo Jeeta Wohi Sikandar full song"),
     ("Tadap Tadap", "KK", "Tadap Tadap Hum Dil De Chuke Sanam full song"),
     ("Agar Tum Saath Ho", "Arijit Singh, Alka Yagnik", "Agar Tum Saath Ho Tamasha official")]
LABELS = ("T-Series", "Sony Music", "Zee Music", "YRF", "Tips", "Saregama", "Eros", "UTV", "Venus", "Shemaroo", "Dharma", "Jasleen Royal", "Times Music", "Sony")
def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"}), timeout=20).read()
def vids(o):
    if isinstance(o, dict):
        if "videoRenderer" in o: yield o["videoRenderer"]
        for v in o.values(): yield from vids(v)
    elif isinstance(o, list):
        for v in o: yield from vids(v)
out = []
for title, artist, q in Q:
    body = {"context": {"client": {"clientName": "WEB", "clientVersion": "2.20241120.01.00", "hl": "en", "gl": "IN"}}, "query": q}
    r = urllib.request.Request("https://www.youtube.com/youtubei/v1/search?prettyPrint=false", data=json.dumps(body).encode(),
                               headers={"Content-Type": "application/json", "User-Agent": "Mozilla/5.0"})
    vs = list(vids(json.load(urllib.request.urlopen(r, timeout=20))))
    def owner(v): return "".join(x["text"] for x in v.get("ownerText", {}).get("runs", []))
    pick = next((v for v in vs if any(l.lower() in owner(v).lower() for l in LABELS)), vs[0])
    vid = pick["videoId"]
    data = None
    for name in ("maxresdefault", "hq720", "mqdefault"):
        try:
            data = get(f"https://i.ytimg.com/vi/{vid}/{name}.jpg"); break
        except Exception:
            pass
    i = len(out) + 1
    open(f"real2/{i}.jpg", "wb").write(data)
    out.append({"title": title, "artist": artist, "videoId": vid, "art": f"{i}.jpg"})
    print(i, title, "|", owner(pick), "|", "".join(x["text"] for x in pick["title"]["runs"])[:70])
json.dump(out, open("real2/songs.json", "w"), indent=1)
