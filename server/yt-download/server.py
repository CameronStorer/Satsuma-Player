"""Tiny LAN service that downloads YouTube/SoundCloud audio as tagged MP3s into the Music folder.

Endpoints (all JSON, CORS open; the token is the guard):
  GET  /health                          -> {"ok": true, "ffmpeg": bool}
  GET  /jobs             (X-Token)      -> {"jobs": [...]}  newest first
  GET  /preview?url=...  (X-Token)      -> {"artist", "title", "album", "thumbnail"}
  GET  /prefs            (X-Token)      -> {"playlists": {id: {"rating"?, "pinned"?, "cover"?, "sort"?}}}
  PUT  /prefs/playlists/<id> (X-Token)  {"rating"?: 0-5, "pinned"?: bool, "favorite"?: bool,
                                         "cover"?: {"angle", "colors": [3 hex], "letters"} | null,
                                         "sort"?: {"by": "title"|"artist"|..., "asc": bool} | null}
  POST /download         (X-Token)      {"url", "mode": "single"|"playlist", "artist"?, "title"?, "album"?}
  POST /metadata/fill    (X-Token)      merge albums split by featured artists, credit
                                        "A & B" songs to both artists, then fill
                                        missing artists / cover art (iTunes search)
  GET  /metadata/status  (X-Token)      -> {"running", "total", "scanned", "fixed", "finished"?}
  Hub (devices, shared settings, play history, home rows, monthly recap): see hub.py.

Each song gets a cleaned-up artist/title/album tag and square cover art.
Singles land in <root>/<artist>/<title>.mp3, playlists in <root>/<playlist>/NN <title>.mp3.
Jobs run one at a time so the server isn't hammered.
"""

import array
import difflib
import hashlib
import json
import os
import queue
import re
import shutil
import subprocess
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, urlparse
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from hub import Hub

MUSIC_ROOT = os.environ.get("YT_MUSIC_ROOT", "/mnt/data/nextcloud_files/cam/files/Music/YouTube")
YT_DLP = os.environ.get("YT_DLP", os.path.expanduser("~/.local/bin/yt-dlp"))
TOKEN = os.environ.get("YT_TOKEN", "")
# Finsuma apps can sign in with their Navidrome login instead of the token: the service asks
# Navidrome to confirm it (X-Subsonic-Auth: "u=...&t=...&s=..." or "u=...&p=...").
NAVIDROME_URL = os.environ.get("NAVIDROME_URL", "http://127.0.0.1:4533").rstrip("/")
_subsonic_ok = {}  # auth string -> time it was confirmed
_subsonic_lock = threading.Lock()
SUBSONIC_CACHE_SECONDS = 600


def subsonic_auth_ok(auth):
    """True if Navidrome accepts these Subsonic credentials (cached for 10 minutes)."""
    if not auth or len(auth) > 1000:
        return False
    params = parse_qs(auth)
    user = (params.get("u") or [""])[0]
    if not user or not (params.get("t") and params.get("s") or params.get("p")):
        return False
    now = time.time()
    with _subsonic_lock:
        if now - _subsonic_ok.get(auth, 0) < SUBSONIC_CACHE_SECONDS:
            return True
    query = {"u": user, "v": "1.16.1", "c": "finsuma-server", "f": "json"}
    for key in ("t", "s", "p"):
        if params.get(key):
            query[key] = params[key][0]
    try:
        from urllib.parse import urlencode
        from urllib.request import urlopen
        with urlopen(NAVIDROME_URL + "/rest/ping?" + urlencode(query), timeout=5) as res:
            ok = json.load(res).get("subsonic-response", {}).get("status") == "ok"
    except Exception:
        ok = False
    if ok:
        with _subsonic_lock:
            _subsonic_ok[auth] = now
    return ok


_waveforms = {}  # song id -> peaks, most recent last
_waveform_lock = threading.Lock()
WAVEFORM_BARS = 400


def waveform(auth, song_id):
    """Peak levels (0-1, WAVEFORM_BARS of them) of a song, for the app's waveform seek bar (1.2's
    Playerbar slider: Waveform). ffmpeg decodes Navidrome's stream at a low rate, mono."""
    with _waveform_lock:
        if song_id in _waveforms:
            peaks = _waveforms.pop(song_id)
            _waveforms[song_id] = peaks
            return peaks
    params = parse_qs(auth or "")
    from urllib.parse import urlencode
    query = {"id": song_id, "v": "1.16.1", "c": "finsuma-server", "format": "raw"}
    for key in ("u", "t", "s", "p"):
        if params.get(key):
            query[key] = params[key][0]
    # The file goes in on stdin so the sign-in never shows up in a process list.
    with urlopen(NAVIDROME_URL + "/rest/stream?" + urlencode(query), timeout=30) as res:
        data = res.read(200 * 1024 * 1024)
    out = subprocess.run(["ffmpeg", "-v", "error", "-i", "pipe:0", "-ac", "1", "-ar", "4000", "-f", "s16le", "-"],
                         input=data, capture_output=True, timeout=120, check=True).stdout
    samples = array.array("h", out[: len(out) // 2 * 2])
    n = len(samples)
    if n == 0:
        raise ValueError("no audio")
    step = max(1, n // WAVEFORM_BARS)
    peaks = []
    for i in range(0, step * WAVEFORM_BARS, step):
        chunk = samples[i:i + step]
        peaks.append(max(max(chunk), -min(chunk)) / 32768 if chunk else 0)
    top = max(peaks) or 1
    peaks = [round(p / top, 3) for p in peaks]
    with _waveform_lock:
        _waveforms[song_id] = peaks
        while len(_waveforms) > 500:
            _waveforms.pop(next(iter(_waveforms)))
    return peaks


def navidrome_similar(auth, song_id, count):
    """Similar songs from Navidrome, asked with the app's own sign-in. [] without one."""
    params = parse_qs(auth or "")
    if not params.get("u"):
        return []
    from urllib.parse import urlencode
    query = {"id": song_id, "count": count, "v": "1.16.1", "c": "finsuma-server", "f": "json"}
    for key in ("u", "t", "s", "p"):
        if params.get(key):
            query[key] = params[key][0]
    with urlopen(NAVIDROME_URL + "/rest/getSimilarSongs?" + urlencode(query), timeout=5) as res:
        data = json.load(res).get("subsonic-response", {})
    out = []
    for song in (data.get("similarSongs") or {}).get("song") or []:
        out.append({"id": song.get("id"), "title": song.get("title"), "artist": song.get("artist"),
                    "artistId": song.get("artistId"), "album": song.get("album"),
                    "albumId": song.get("albumId"), "coverArt": song.get("coverArt"),
                    "duration": song.get("duration")})
    return out


PORT = int(os.environ.get("YT_PORT", "3200"))
MAX_JOBS_KEPT = 50
# Finsuma playlist ratings and pins (Navidrome can't store or return these for playlists).
PREFS_FILE = os.environ.get("YT_PREFS_FILE", os.path.join(MUSIC_ROOT, ".finsuma-prefs.json"))
prefs_lock = threading.Lock()
HUB_DB = os.environ.get("FINSUMA_HUB_DB", os.path.join(os.path.dirname(PREFS_FILE), ".finsuma-hub.sqlite"))
hub = None  # opened in main
INCOMING = os.path.join(MUSIC_ROOT, ".incoming")

ALLOWED_HOSTS = {
    "www.youtube.com", "youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be",
    "soundcloud.com", "www.soundcloud.com", "m.soundcloud.com", "on.soundcloud.com",
}

META_FIELDS = "filepath,id,title,track,artist,artists,album_artist,album_artists,creator,uploader,channel,album,release_year,upload_date,playlist_title,playlist_index"

COMMON = [
    "--extract-audio",
    "--audio-format", "mp3",
    "--audio-quality", "0",
    "--embed-metadata",
    "--embed-thumbnail",
    "--convert-thumbnails", "jpg",
    # Crop the 16:9 YouTube thumbnail to a square album cover.
    "--ppa", "ThumbnailsConvertor+FFmpeg_o:-c:v mjpeg -vf crop=\"'if(gt(ih,iw),iw,ih)':'if(gt(iw,ih),ih,iw)'\"",
    "--no-overwrites",
    "--newline",
    "--progress",
    "--no-simulate",
    "--progress-template", "download:PROGRESS %(progress._percent_str)s",
    "--print", "before_dl:TITLE %(title)s",
    "--print", f"after_move:META %(.{{{META_FIELDS}}})j",
]

# YouTube needs a JavaScript runtime to solve its playback challenges. yt-dlp uses
# deno by default; fall back to node if that's what the machine has.
JS_RUNTIME_ARGS = [] if shutil.which("deno") or not shutil.which("node") else ["--js-runtimes", "node"]

jobs = {}
jobs_lock = threading.Lock()
work = queue.Queue()


# ---------------------------------------------------------------- metadata

JUNK_WORDS = ("official", "video", "lyric", "audio", "visuali", "hd", "hq", "4k", "mv", "m/v", "full song", "clip")
KEEP_WORDS = ("remix", "feat", "ft.", "live", "version", "edit", "mix", "acoustic", "cover", "remaster", "prod")


def _strip_junk(text):
    def drop(match):
        inner = match.group(1).lower()
        if any(k in inner for k in KEEP_WORDS):
            return match.group(0)
        if any(re.search(rf"(^|\W){re.escape(w)}", inner) for w in JUNK_WORDS):
            return ""
        return match.group(0)

    text = re.sub(r"\s*[\(\[【]([^\)\]】]*)[\)\]】]", drop, text)
    text = re.sub(r"\s+#\S+", "", text)  # hashtags
    text = re.sub(r"\s*\|.*$", "", text)  # "Song | Channel extras"
    text = re.sub(r"\s+", " ", text).strip(" -–—\"'“”")
    return text


def _clean_channel(name):
    name = re.sub(r"\s*-\s*Topic$", "", name or "")
    name = re.sub(r"(VEVO|Official|OfficialChannel)$", "", name, flags=re.I).strip()
    return name or "Unknown Artist"


def clean_meta(info):
    track = info.get("track")
    artist = info.get("artist") or info.get("creator")
    raw_title = info.get("title") or "Unknown"

    if track and artist:  # YouTube Music gives real tags
        title = track
    else:
        cleaned = _strip_junk(raw_title)
        split = re.match(r"^(.+?)\s+[-–—]\s+(.+)$", cleaned)
        if split:
            artist, title = split.group(1), split.group(2)
        else:
            artist = artist or _clean_channel(info.get("channel") or info.get("uploader"))
            title = cleaned

    title = _strip_junk(title) or raw_title
    artist = _strip_junk(artist) or "Unknown Artist"
    year = str(info.get("release_year") or (info.get("upload_date") or "")[:4] or "")
    album_artist = info.get("album_artist") or (info.get("artists") or [None])[0] or primary_artist(artist)
    return {"artist": artist, "title": title, "album": info.get("album") or title, "year": year,
            "album_artist": album_artist}


FEATURING = re.compile(r"\s*(?:,|;|\s/\s|\(?\b(?:feat|ft|featuring|with)\b\.?)\s*.*$", re.I)


def primary_artist(artist):
    """'Drake, Future' or 'Drake feat. Future' -> 'Drake'. Navidrome keys albums on the album
    artist, so tagging each track with its featured guests splits one album into many."""
    return FEATURING.sub("", artist or "").strip() or artist


def _safe(name):
    name = re.sub(r'[\\/:*?"<>|\x00-\x1f]', "", name).strip(" .")
    return name[:120] or "Unknown"


def _unique(path):
    base, ext = os.path.splitext(path)
    n = 2
    while os.path.exists(path):
        path = f"{base} ({n}){ext}"
        n += 1
    return path


def tag_and_place(info, job):
    """Rewrite tags with ffmpeg (audio + cover copied as-is) and move to the final path."""
    src = info["filepath"]
    meta = clean_meta(info)
    tags = {"artist": meta["artist"], "title": meta["title"], "date": meta["year"]}

    if job["mode"] == "playlist":
        index = int(info.get("playlist_index") or 0)
        tags.update(album=info.get("playlist_title") or "YouTube", album_artist="Various Artists",
                    compilation="1", track=str(index))
        dest = os.path.join(os.path.dirname(src), f"{index:02d} {_safe(meta['title'])}.mp3")
    else:
        for key in ("artist", "title", "album"):
            if job.get(f"set_{key}"):
                meta[key] = job[f"set_{key}"]
        album_artist = meta["artist"] if job.get("set_artist") else meta["album_artist"]
        tags.update(artist=meta["artist"], title=meta["title"], album=meta["album"], album_artist=album_artist)
        dest = os.path.join(MUSIC_ROOT, _safe(meta["artist"]), f"{_safe(meta['title'])}.mp3")

    os.makedirs(os.path.dirname(dest), exist_ok=True)
    dest = _unique(dest) if os.path.abspath(dest) != os.path.abspath(src) else dest
    tmp = src + ".tagging.mp3"
    cmd = ["ffmpeg", "-loglevel", "error", "-y", "-i", src, "-map", "0", "-c", "copy", "-id3v2_version", "3"]
    for key, value in tags.items():
        if value:
            cmd += ["-metadata", f"{key}={value}"]
    # Drop YouTube's video description and category; they're noise in a music library.
    for key in ("description", "synopsis", "genre"):
        cmd += ["-metadata", f"{key}="]
    result = subprocess.run([*cmd, tmp], capture_output=True, text=True)
    if result.returncode == 0:
        os.replace(tmp, src)
    else:
        print(f"[tagging failed] {src}: {result.stderr[-500:]}", flush=True)
        if os.path.exists(tmp):
            os.remove(tmp)
    shutil.move(src, dest)
    if job["mode"] != "playlist" and not job.get("set_artist"):
        # YouTube Music lists each credited artist on its own, so "A & B" stays one band
        # when it is one. Navidrome then files the song under each of them.
        try:
            write_artist_lists(dest, info.get("artists") or [], info.get("album_artists") or [])
        except Exception as exc:
            print(f"[tagging] artist lists for {dest}: {exc}", flush=True)
    return os.path.relpath(dest, MUSIC_ROOT)


def preview(url):
    result = subprocess.run(
        [YT_DLP, "-J", "--no-playlist", "--skip-download", "--no-warnings", *JS_RUNTIME_ARGS, url],
        capture_output=True, text=True, timeout=60,
    )
    if result.returncode != 0:
        raise RuntimeError((result.stderr.strip().splitlines() or ["couldn't read that video"])[-1])
    info = json.loads(result.stdout)
    meta = clean_meta(info)
    return {**meta, "thumbnail": info.get("thumbnail"), "duration": info.get("duration")}


# ---------------------------------------------------------------- playlist prefs

def load_prefs():
    try:
        with open(PREFS_FILE, encoding="utf-8") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except (FileNotFoundError, json.JSONDecodeError):
        return {}


def update_playlist_pref(playlist_id, changes):
    with prefs_lock:
        prefs = load_prefs()
        playlists = prefs.setdefault("playlists", {})
        entry = playlists.get(playlist_id, {})
        if "rating" in changes:
            rating = changes["rating"]
            if rating in (None, 0):
                entry.pop("rating", None)
            elif isinstance(rating, int) and 1 <= rating <= 5:
                entry["rating"] = rating
        if "pinned" in changes:
            if changes["pinned"]:
                entry["pinned"] = True
            else:
                entry.pop("pinned", None)
        if "favorite" in changes:
            if changes["favorite"]:
                entry["favorite"] = True
            else:
                entry.pop("favorite", None)
        if "cover" in changes:
            # Generated cover drawn by the app: {"angle": deg, "colors": [3 x "#rrggbb"], "letters": "AB"}.
            cover = changes["cover"]
            if (
                isinstance(cover, dict)
                and isinstance(cover.get("angle"), (int, float))
                and isinstance(cover.get("colors"), list)
                and len(cover["colors"]) == 3
                and all(isinstance(c, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", c) for c in cover["colors"])
            ):
                entry["cover"] = {
                    "angle": cover["angle"] % 360,
                    "colors": cover["colors"],
                    "letters": str(cover.get("letters", ""))[:4],
                }
            else:
                entry.pop("cover", None)
        if "sort" in changes:
            # The song order picked on the playlist's page, the same on every device.
            sort = changes["sort"]
            if isinstance(sort, dict) and isinstance(sort.get("by"), str) and re.fullmatch(r"[a-z]{1,16}", sort["by"]):
                entry["sort"] = {"by": sort["by"], "asc": sort.get("asc") is not False}
            else:
                entry.pop("sort", None)
        if entry:
            playlists[playlist_id] = entry
        else:
            playlists.pop(playlist_id, None)
        tmp = PREFS_FILE + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(prefs, f, indent=1)
        os.replace(tmp, PREFS_FILE)
        return entry



# ---------------------------------------------------------------- metadata grabber

meta_state = {"running": False, "total": 0, "scanned": 0, "fixed": 0, "finished": None}
meta_lock = threading.Lock()
_lookup_cache = {}
MISSING_ARTISTS = {"", "unknown", "unknown artist", "<unknown>", "various artists"}


def _http_get(url, timeout=10):
    request = Request(url, headers={"User-Agent": "SatsumaServer/1.0"})
    with urlopen(request, timeout=timeout) as response:
        return response.read()


def lookup_track(artist, title):
    """Best iTunes match for a song as {artist, album, art}, or None. Cached per query."""
    key = (artist or "").lower(), (title or "").lower()
    if key in _lookup_cache:
        return _lookup_cache[key]
    found = None
    try:
        term = quote(f"{artist} {title}".strip())
        data = json.loads(_http_get(f"https://itunes.apple.com/search?term={term}&media=music&entity=song&limit=5"))
        matches = []
        for item in data.get("results", []):
            score = difflib.SequenceMatcher(None, (item.get("trackName") or "").lower(), (title or "").lower()).ratio()
            if artist and artist.lower() not in (item.get("artistName") or "").lower():
                continue
            if score >= 0.8:
                matches.append((score, item))
        # With no artist to go on, a title like "Blinding Lights" matches covers by other artists.
        # Only trust the result when every match is by the same artist.
        if matches and (artist or len({m[1].get("artistName") for m in matches}) == 1):
            item = max(matches, key=lambda m: m[0])[1]
            art = (item.get("artworkUrl100") or "").replace("100x100bb", "600x600bb")
            found = {"artist": item.get("artistName"), "album": item.get("collectionName"), "art": art}
    except Exception as exc:
        print(f"[metadata] lookup failed for {title!r}: {exc}", flush=True)
        return None  # not cached: try again next time
    _lookup_cache[key] = found
    return found


def fill_file(path):
    """Add a missing artist and/or cover to one MP3. Returns True if the file changed."""
    from mutagen.id3 import APIC, ID3, ID3NoHeaderError, TALB, TIT2, TPE1
    try:
        tags = ID3(path)
    except ID3NoHeaderError:
        tags = ID3()
    artist = str(tags["TPE1"]) if "TPE1" in tags else ""
    title = str(tags["TIT2"]) if "TIT2" in tags else os.path.splitext(os.path.basename(path))[0]
    need_artist = artist.strip().lower() in MISSING_ARTISTS
    need_cover = not tags.getall("APIC")
    if not (need_artist or need_cover):
        return False
    match = lookup_track("" if need_artist else artist, title)
    if not match:
        return False
    changed = False
    if need_artist and match.get("artist"):
        tags.setall("TPE1", [TPE1(encoding=3, text=match["artist"])])
        if "TIT2" not in tags:
            tags.setall("TIT2", [TIT2(encoding=3, text=title)])
        if match.get("album") and "TALB" not in tags:
            tags.setall("TALB", [TALB(encoding=3, text=match["album"])])
        changed = True
    if need_cover and match.get("art"):
        try:
            tags.setall("APIC", [APIC(encoding=3, mime="image/jpeg", type=3, desc="Cover", data=_http_get(match["art"], 15))])
            changed = True
        except Exception as exc:
            print(f"[metadata] cover download failed for {title!r}: {exc}", flush=True)
    if changed:
        tags.save(path, v2_version=3)
    return changed


def shared_artist(names):
    """The artist that differing names have in common before their guests, or None."""
    if len(names) < 2:
        return None
    lowered = [n.lower() for n in names]
    for end in range(len(os.path.commonprefix(lowered)), 0, -1):
        if all(len(n) == end or FEATURING.match(n[end:]) for n in lowered):
            return next(iter(names))[:end].strip() or None
    return None


JOINERS = re.compile(r"\s*(?:&|,|;|\s/\s|\band\b)\s*", re.I)
GUESTS = re.compile(r"\s*\(?\b(?:feat|ft|featuring|with)\b\.?\s*", re.I)


def write_artist_lists(path, artists, album_artists):
    """Write the ARTISTS / ALBUM ARTISTS tags Navidrome reads as one entry per artist.
    Lists of one are skipped: the plain artist tag already says the same."""
    from mutagen.id3 import ID3, TXXX
    lists = {"ARTISTS": artists, "ALBUM ARTISTS": album_artists}
    lists = {k: v for k, v in lists.items() if len(v) > 1}
    if not lists:
        return False
    tags = ID3(path)
    for desc, values in lists.items():
        tags.setall(f"TXXX:{desc}", [TXXX(encoding=3, desc=desc, text=list(values))])
    tags.save(path, v2_version=4)  # v2.4 keeps multiple values apart
    return True


def split_credit(name, known):
    """'Drake & Future feat. Young Thug' -> ['Drake', 'Future', 'Young Thug'], but only splits
    an 'A & B' or 'A, B' part when every piece is an artist the library already has on its
    own, so a band like 'Simon & Garfunkel' or 'Earth, Wind & Fire' stays whole."""
    out = []
    for part in [p for p in GUESTS.split(name) if p.strip()]:
        part = part.strip(" ()")
        pieces = [p for p in JOINERS.split(part) if p]
        out += pieces if len(pieces) > 1 and all(p.lower() in known for p in pieces) else [part]
    return list(dict.fromkeys(out))


def credit_joint_artists(files):
    """Credit a song by 'A & B' to both A and B instead of a combined artist 'A & B'.
    Returns the number of files changed."""
    from mutagen.id3 import ID3
    found = []
    for path in files:
        try:
            tags = ID3(path)
        except Exception:
            continue
        found.append((path, tags))
    known = {str(t[f]).strip().lower() for _, t in found for f in ("TPE1", "TPE2") if f in t}
    changed = 0
    for path, tags in found:
        if tags.getall("TXXX:ARTISTS") or tags.getall("TXXX:ALBUM ARTISTS"):
            continue  # already credited one by one
        artists = split_credit(str(tags["TPE1"]), known) if "TPE1" in tags else []
        album_artists = split_credit(str(tags["TPE2"]), known) if "TPE2" in tags else []
        if write_artist_lists(path, artists, album_artists):
            changed += 1
    return changed


def merge_split_albums(files):
    """Give every track of an album one album artist, so Navidrome stops showing it as one
    album per track. Only touches an album whose tracks disagree on the album artist (or the
    artist, when there is none) only by featured guests: 'Drake' and 'Drake, Future' become
    'Drake'; or whose tracks all carry the same cover picture. Returns files changed."""
    from mutagen.id3 import ID3, TPE2
    albums = {}
    for path in files:
        try:
            tags = ID3(path)
        except Exception:
            continue
        album = str(tags["TALB"]).strip().lower() if "TALB" in tags else ""
        artist = str(tags["TPE2"] if "TPE2" in tags else tags["TPE1"] if "TPE1" in tags else "").strip()
        if album and artist:
            albums.setdefault(album, []).append((path, tags, artist))
    changed = 0
    for tracks in albums.values():
        target = shared_artist({artist for _, _, artist in tracks})
        if not target and len(tracks) > 1:
            # Same title and the very same cover picture: one album, even when the artists
            # differ completely. Credit it to the artist most of its tracks name.
            covers = {hashlib.sha1(t.getall("APIC")[0].data).digest() if t.getall("APIC") else None
                      for _, t, _ in tracks}
            names = [artist for _, _, artist in tracks]
            if len(covers) == 1 and None not in covers and len(set(names)) > 1:
                target = max(set(names), key=lambda n: (names.count(n), -len(n)))
        if not target:
            continue
        for path, tags, artist in tracks:
            if artist != target or "TPE2" not in tags:
                tags.setall("TPE2", [TPE2(encoding=3, text=target)])
                tags.save(path, v2_version=3)
                changed += 1
    return changed


def run_metadata_fill():
    files = [os.path.join(d, f) for d, _, names in os.walk(MUSIC_ROOT) for f in names if f.lower().endswith(".mp3")]
    with meta_lock:
        meta_state.update(running=True, total=len(files), scanned=0, fixed=0, finished=None)
    try:
        merged = merge_split_albums(files)
        with meta_lock:
            meta_state["fixed"] += merged
    except Exception as exc:
        print(f"[metadata] merging split albums failed: {exc}", flush=True)
    try:
        credited = credit_joint_artists(files)
        with meta_lock:
            meta_state["fixed"] += credited
    except Exception as exc:
        print(f"[metadata] crediting joint artists failed: {exc}", flush=True)
    for path in files:
        try:
            if fill_file(path):
                with meta_lock:
                    meta_state["fixed"] += 1
        except Exception as exc:
            print(f"[metadata] {path}: {exc}", flush=True)
        with meta_lock:
            meta_state["scanned"] += 1
        time.sleep(0.3)  # be polite to the lookup service
    with meta_lock:
        meta_state.update(running=False, finished=time.time())
    print(f"[metadata] done: {meta_state['fixed']} of {len(files)} files updated", flush=True)


def start_metadata_fill():
    with meta_lock:
        if meta_state["running"]:
            return False
        meta_state["running"] = True
    threading.Thread(target=run_metadata_fill, daemon=True).start()
    return True


# ---------------------------------------------------------------- jobs

def update(job_id, **fields):
    with jobs_lock:
        if job_id in jobs:
            jobs[job_id].update(fields)


def run_job(job):
    job_id, url, mode = job["id"], job["url"], job["mode"]
    if mode == "playlist":
        template = os.path.join(MUSIC_ROOT, "%(playlist_title)s", "%(playlist_index)02d %(id)s.%(ext)s")
        args = ["--yes-playlist"]
    else:
        template = os.path.join(INCOMING, "%(id)s.%(ext)s")
        args = ["--no-playlist"]
    cmd = [YT_DLP, *COMMON, *JS_RUNTIME_ARGS, *args, "-o", template, url]

    update(job_id, status="running", started=time.time())
    files, tail = [], []
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for line in proc.stdout:
        line = line.rstrip()
        if line.startswith("PROGRESS "):
            match = re.search(r"([\d.]+)%", line)
            if match:
                update(job_id, progress=float(match.group(1)))
        elif line.startswith("TITLE "):
            update(job_id, title=line[6:], progress=0.0)
        elif line.startswith("META "):
            try:
                files.append(tag_and_place(json.loads(line[5:]), job))
            except Exception as exc:
                tail.append(f"ERROR tagging: {exc}")
            update(job_id, files=list(files))
        else:
            tail = (tail + [line])[-20:]
    proc.wait()

    ok = bool(files) and (proc.returncode == 0 or mode == "playlist")
    errors = [l for l in tail if "ERROR" in l]
    if mode == "single" and files:
        update(job_id, title=os.path.splitext(os.path.basename(files[0]))[0])
    update(
        job_id,
        status="done" if ok else "failed",
        finished=time.time(),
        progress=100.0 if ok else job.get("progress", 0),
        error=None if ok and not errors else "\n".join(errors or tail[-5:])[-1500:],
    )
    print(f"[{'ok' if ok else 'failed'}] {mode} {url} ({len(files)} files)", flush=True)


def worker():
    while True:
        job = work.get()
        try:
            run_job(job)
        except Exception as exc:  # keep the worker alive no matter what
            update(job["id"], status="failed", error=str(exc), finished=time.time())


def valid_url(url):
    try:
        parsed = urlparse(url)
    except ValueError:
        return False
    return parsed.scheme == "https" and parsed.hostname in ALLOWED_HOSTS


# ---------------------------------------------------------------- http

# Requests may arrive under /finsuma when the service shares the music server's URL
def _nd_api(jwt, path):
    """A Navidrome native API GET with the app's Navidrome session (x-nd-authorization)."""
    req = Request(NAVIDROME_URL + "/api/" + path, headers={"x-nd-authorization": "Bearer " + jwt})
    try:
        with urlopen(req, timeout=10) as res:
            return json.load(res)
    except HTTPError as exc:
        if exc.code in (401, 403):
            raise PermissionError("only a Navidrome admin can delete songs") from exc
        raise


def _library_file(rel, library_path):
    """The song's file on this machine. Navidrome's library folder first; when the server sees
    the music under another path (Docker), YT_MUSIC_ROOT and the folders above it, or
    NAVIDROME_MUSIC_FOLDER when set."""
    roots, here = [library_path], os.path.abspath(MUSIC_ROOT)
    while os.path.dirname(here) != here:
        roots.append(here)
        here = os.path.dirname(here)
    if os.environ.get("NAVIDROME_MUSIC_FOLDER"):
        roots = [os.environ["NAVIDROME_MUSIC_FOLDER"]]
    for root in filter(None, roots):
        root = os.path.realpath(root)
        path = os.path.realpath(os.path.join(root, rel.lstrip("/")))
        if path.startswith(root + os.sep) and os.path.isfile(path):
            return path, root
    return None, None


AUDIO = (".mp3", ".m4a", ".flac", ".ogg", ".opus", ".wav", ".aac", ".wma", ".aiff", ".ape", ".wv")


def delete_songs(jwt, auth, ids):
    """Deletes song files for a Navidrome admin, then starts a scan."""
    _nd_api(jwt, "user?_end=1")  # admin only: refuses everyone else
    deleted, missing = [], []
    for song_id in ids:
        song = _nd_api(jwt, "song/" + quote(song_id, safe=""))
        path, root = _library_file(song.get("path") or "", song.get("libraryPath") or "")
        if not path:
            missing.append(song_id)
            continue
        os.remove(path)
        deleted.append(song_id)
        # Drop the album folder once only cover art and the like are left in it.
        folder = os.path.dirname(path)
        left = os.listdir(folder)
        if folder != root and len(left) <= 3 and not any(f.lower().endswith(AUDIO) or os.path.isdir(os.path.join(folder, f)) for f in left):
            shutil.rmtree(folder, ignore_errors=True)
            try:
                if os.path.dirname(folder) != root:
                    os.rmdir(os.path.dirname(folder))  # the artist folder, only when now empty
            except OSError:
                pass
    if deleted:
        from urllib.parse import urlencode
        query = {k: v[0] for k, v in parse_qs(auth).items() if k in ("u", "t", "s", "p")}
        query.update(v="1.16.1", c="finsuma-server", f="json")
        try:
            urlopen(NAVIDROME_URL + "/rest/startScan?" + urlencode(query), timeout=10).close()
        except Exception:
            pass
    return {"deleted": deleted, "missing": missing}


# (reverse proxy or Cloudflare tunnel path rule); the prefix is optional.
PATH_PREFIX = "/finsuma"


def route(raw_path):
    parsed = urlparse(raw_path)
    path = parsed.path
    if path == PATH_PREFIX or path.startswith(PATH_PREFIX + "/"):
        path = path[len(PATH_PREFIX):] or "/"
    return path, parsed.query


class Handler(BaseHTTPRequestHandler):
    def _reply(self, code, payload):
        body = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self._cors()
        self.end_headers()
        self.wfile.write(body)
        return True

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, X-Token, X-Subsonic-Auth, X-Finsuma-User, X-ND-Authorization")

    def _authed(self):
        if TOKEN and self.headers.get("X-Token") == TOKEN:
            return True
        return subsonic_auth_ok(self.headers.get("X-Subsonic-Auth", ""))

    def _user(self):
        """Whose hub data this is: the Navidrome login, else X-Finsuma-User (token sign-in)."""
        user = (parse_qs(self.headers.get("X-Subsonic-Auth", "")).get("u") or [""])[0]
        return (user or self.headers.get("X-Finsuma-User") or "owner")[:100]

    def _body(self):
        length = int(self.headers.get("Content-Length", "0"))
        if length > 2_000_000:
            raise ValueError("request too large")
        data = json.loads(self.rfile.read(length) or b"{}")
        if not isinstance(data, dict):
            raise ValueError("expected an object")
        return data

    def _hub(self, method, path, query):
        """Hub routes; returns None when the path is not one of them."""
        user = self._user()
        params = parse_qs(query)
        try:
            if method == "GET" and path == "/devices":
                return self._reply(200, {"devices": hub.devices(user), "now": time.time()})
            if method == "GET" and path == "/resume":
                device = (params.get("device") or [""])[0]
                return self._reply(200, {"resume": hub.resume(user, device), "now": time.time()})
            if path == "/settings" and method == "GET":
                return self._reply(200, hub.settings(user))
            if path == "/settings" and method == "PUT":
                return self._reply(200, hub.put_settings(user, self._body()))
            if method == "POST" and path == "/plays":
                data = self._body()
                plays = data.get("plays") if isinstance(data.get("plays"), list) else [data]
                return self._reply(200, {"added": hub.add_plays(user, plays)})
            if method == "GET" and path == "/home":
                return self._reply(200, hub.home(user))
            if method == "GET" and path == "/mixes":
                tz = int((params.get("tz") or ["0"])[0])
                auth = self.headers.get("X-Subsonic-Auth", "")
                similar = lambda song_id, count: navidrome_similar(auth, song_id, count)  # noqa: E731
                return self._reply(200, hub.mixes(user, similar, max(-900, min(900, tz))))
            if method == "GET" and path == "/recap":
                month = (params.get("month") or [time.strftime("%Y-%m", time.gmtime())])[0]
                return self._reply(200, hub.recap(user, month))
            match = re.fullmatch(r"/devices/([A-Za-z0-9_.-]{1,64})", path)
            if match and method == "PUT":
                return self._reply(200, hub.put_device(user, match.group(1), self._body()))
            match = re.fullmatch(r"/devices/([A-Za-z0-9_.-]{1,64})/(command|commands)", path)
            if match and method == "POST" and match.group(2) == "command":
                return self._reply(200, hub.send_command(user, match.group(1), self._body()))
            if match and method == "GET" and match.group(2) == "commands":
                wait = float((params.get("wait") or ["0"])[0])
                return self._reply(200, {"commands": hub.take_commands(user, match.group(1), wait)})
        except (ValueError, json.JSONDecodeError) as exc:
            return self._reply(400, {"error": str(exc)})
        return None

    def do_OPTIONS(self):
        self.send_response(204)
        self._cors()
        self.end_headers()

    def do_GET(self):
        route_path, query = route(self.path)
        if route_path == "/health":
            return self._reply(200, {"ok": True, "ffmpeg": bool(shutil.which("ffmpeg"))})
        if not self._authed():
            return self._reply(401, {"error": "bad token"})
        if self._hub("GET", route_path, query) is not None:
            return
        if route_path == "/prefs":
            with prefs_lock:
                prefs = load_prefs()
            return self._reply(200, {"playlists": prefs.get("playlists", {})})
        if route_path == "/metadata/status":
            with meta_lock:
                return self._reply(200, dict(meta_state))
        if route_path == "/jobs":
            with jobs_lock:
                listed = sorted(jobs.values(), key=lambda j: j["created"], reverse=True)
            return self._reply(200, {"jobs": listed})
        if route_path == "/waveform":
            song_id = (parse_qs(query).get("id") or [""])[0]
            if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", song_id):
                return self._reply(400, {"error": "bad id"})
            try:
                return self._reply(200, {"peaks": waveform(self.headers.get("X-Subsonic-Auth", ""), song_id)})
            except Exception as exc:
                return self._reply(502, {"error": str(exc)[:200]})
        if route_path == "/preview":
            url = (parse_qs(query).get("url") or [""])[0]
            if not valid_url(url):
                return self._reply(400, {"error": "only https YouTube or SoundCloud links are accepted"})
            try:
                return self._reply(200, preview(url))
            except Exception as exc:
                return self._reply(502, {"error": str(exc)})
        return self._reply(404, {"error": "not found"})

    def do_PUT(self):
        path, query = route(self.path)
        if not self._authed():
            return self._reply(401, {"error": "bad token"})
        if self._hub("PUT", path, query) is not None:
            return
        match = re.fullmatch(r"/prefs/playlists/([A-Za-z0-9_-]{1,64})", path)
        if not match:
            return self._reply(404, {"error": "not found"})
        length = int(self.headers.get("Content-Length", "0"))
        try:
            changes = json.loads(self.rfile.read(length) or b"{}")
        except json.JSONDecodeError:
            return self._reply(400, {"error": "invalid JSON"})
        if not isinstance(changes, dict):
            return self._reply(400, {"error": "expected an object"})
        return self._reply(200, update_playlist_pref(match.group(1), changes))

    def do_POST(self):
        path, query = route(self.path)
        if path == "/plays" or re.fullmatch(r"/devices/[A-Za-z0-9_.-]{1,64}/command", path):
            if not self._authed():
                return self._reply(401, {"error": "bad token"})
            self._hub("POST", path, query)
            return
        if path == "/library/delete":
            jwt = self.headers.get("X-ND-Authorization", "")
            if not self._authed() or not jwt:
                return self._reply(401, {"error": "sign in with Navidrome to delete songs"})
            try:
                ids = self._body().get("ids")
                if not isinstance(ids, list) or not ids or len(ids) > 500:
                    raise ValueError("ids must be a list of song ids")
                return self._reply(200, delete_songs(jwt, self.headers.get("X-Subsonic-Auth", ""), [str(i)[:64] for i in ids]))
            except PermissionError as exc:
                return self._reply(403, {"error": str(exc)})
            except (ValueError, json.JSONDecodeError) as exc:
                return self._reply(400, {"error": str(exc)})
        if path == "/metadata/fill":
            self.rfile.read(int(self.headers.get("Content-Length", "0") or 0))  # drain, or the client sees a broken pipe
            if not self._authed():
                return self._reply(401, {"error": "bad token"})
            return self._reply(202, {"started": start_metadata_fill()})
        if path != "/download":
            return self._reply(404, {"error": "not found"})
        if not self._authed():
            return self._reply(401, {"error": "bad token"})
        if not shutil.which("ffmpeg"):
            return self._reply(500, {"error": "ffmpeg is not installed on the server"})

        length = int(self.headers.get("Content-Length", "0"))
        try:
            data = json.loads(self.rfile.read(length) or b"{}")
        except json.JSONDecodeError:
            return self._reply(400, {"error": "invalid JSON"})

        url = str(data.get("url", "")).strip()
        mode = data.get("mode", "single")
        if not valid_url(url):
            return self._reply(400, {"error": "only https YouTube or SoundCloud links are accepted"})
        if mode not in ("single", "playlist"):
            return self._reply(400, {"error": "mode must be single or playlist"})

        job = {
            "id": uuid.uuid4().hex[:12],
            "url": url,
            "mode": mode,
            "status": "queued",
            "title": None,
            "progress": 0.0,
            "files": [],
            "error": None,
            "created": time.time(),
        }
        for key in ("artist", "title", "album"):
            value = data.get(key)
            if isinstance(value, str) and value.strip():
                job[f"set_{key}"] = value.strip()[:200]
        with jobs_lock:
            jobs[job["id"]] = job
            for old in sorted(jobs.values(), key=lambda j: j["created"])[:-MAX_JOBS_KEPT]:
                if old["status"] in ("done", "failed"):
                    del jobs[old["id"]]
        work.put(job)
        return self._reply(202, job)

    def log_message(self, fmt, *args):
        line = args[0] if args else ""
        if not isinstance(line, str) or not any(p in line for p in ("/jobs", "/devices/")):
            print(fmt % args, flush=True)


if __name__ == "__main__":
    os.umask(0o002)  # keep files group-readable for Navidrome (www-data)
    os.makedirs(INCOMING, exist_ok=True)
    hub = Hub(HUB_DB)
    threading.Thread(target=worker, daemon=True).start()
    print(f"yt-download listening on :{PORT}, writing to {MUSIC_ROOT}", flush=True)
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
