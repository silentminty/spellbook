#!/usr/bin/env python3
"""Mock Immich 3.4.2 server for exercising the native client in the simulator."""
import base64, json, math, os, random, re, subprocess, sys, threading
from datetime import datetime, timedelta, timezone
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs

HERE = os.path.dirname(os.path.abspath(__file__))
MEDIA = os.path.join(HERE, "media")
KEY = "testkey"
# API keys and their permissions (None = all). The limited keys exercise the
# app's permission check on Connect.
KEYS = {
    KEY: None,
    "testkey-limited": {"user.read", "asset.read", "asset.view", "asset.delete"},
    "testkey-noview": {"user.read", "asset.read"},
}
# (method, path regex, permission), as in Immich v3.4.2's @Authenticated decorators.
# First match wins; unlisted routes need no permission here.
ROUTE_PERMISSIONS = [
    ("GET", r"^/api/users/me$", "user.read"),
    ("GET", r"^/api/timeline/buckets?$", "asset.read"),
    ("GET", r"^/api/assets/[^/]+/(thumbnail|video/playback)$", "asset.view"),
    ("GET", r"^/api/assets/[^/]+/original$", "asset.download"),
    ("GET", r"^/api/assets/[^/]+$", "asset.read"),
    ("PUT", r"^/api/assets$", "asset.update"),
    ("DELETE", r"^/api/assets$", "asset.delete"),
    ("POST", r"^/api/trash/", "asset.delete"),
    ("POST", r"^/api/search/(smart|metadata)$", "asset.read"),
    ("GET", r"^/api/search/suggestions$", "asset.read"),
    ("GET", r"^/api/people/[^/]+/statistics$", "person.statistics"),
    ("GET", r"^/api/people(/[^/]+(/thumbnail)?)?$", "person.read"),
    ("GET", r"^/api/faces$", "face.read"),
    ("GET", r"^/api/stacks/[^/]+$", "stack.read"),
    ("GET", r"^/api/map/reverse-geocode$", "map.search"),
    ("GET", r"^/api/map/markers$", "map.read"),
]
random.seed(7)

# ---------- thumbhash encoder (port of the reference) ----------
def rgba_to_thumbhash(w, h, rgba):
    PI = math.pi
    avg_r = avg_g = avg_b = avg_a = 0.0
    for i in range(w * h):
        j = i * 4
        alpha = rgba[j + 3] / 255
        avg_r += alpha / 255 * rgba[j]; avg_g += alpha / 255 * rgba[j + 1]; avg_b += alpha / 255 * rgba[j + 2]; avg_a += alpha
    if avg_a:
        avg_r /= avg_a; avg_g /= avg_a; avg_b /= avg_a
    has_alpha = avg_a < w * h
    l_limit = 5 if has_alpha else 7
    lx = max(1, round(l_limit * w / max(w, h))); ly = max(1, round(l_limit * h / max(w, h)))
    l, p, q, a = [], [], [], []
    for i in range(w * h):
        j = i * 4
        alpha = rgba[j + 3] / 255
        r = avg_r * (1 - alpha) + alpha / 255 * rgba[j]
        g = avg_g * (1 - alpha) + alpha / 255 * rgba[j + 1]
        b = avg_b * (1 - alpha) + alpha / 255 * rgba[j + 2]
        l.append((r + g + b) / 3); p.append((r + g) / 2 - b); q.append(r - g); a.append(alpha)
    def enc(ch, nx, ny):
        dc, ac, scale = 0, [], 0
        for cy in range(ny):
            cx = 0
            while cx * ny < nx * (ny - cy):
                f = 0
                fx = [math.cos(PI / w * cx * (x + 0.5)) for x in range(w)]
                for y in range(h):
                    fy = math.cos(PI / h * cy * (y + 0.5))
                    for x in range(w):
                        f += ch[x + y * w] * fx[x] * fy
                f /= w * h
                if cx or cy:
                    ac.append(f); scale = max(scale, abs(f))
                else:
                    dc = f
                cx += 1
        if scale:
            ac = [0.5 + 0.5 / scale * v for v in ac]
        return dc, ac, scale
    l_dc, l_ac, l_scale = enc(l, max(3, lx), max(3, ly))
    p_dc, p_ac, p_scale = enc(p, 3, 3)
    q_dc, q_ac, q_scale = enc(q, 3, 3)
    is_land = w > h
    h24 = round(63 * l_dc) | (round(31.5 + 31.5 * p_dc) << 6) | (round(31.5 + 31.5 * q_dc) << 12) | (round(31 * l_scale) << 18)
    h16 = (ly if is_land else lx) | (round(63 * p_scale) << 3) | (round(63 * q_scale) << 9) | ((1 if is_land else 0) << 15)
    hb = [h24 & 255, (h24 >> 8) & 255, h24 >> 16, h16 & 255, h16 >> 8]
    acs = l_ac + p_ac + q_ac
    hb += [0] * ((len(acs) + 1) // 2)
    for idx, f in enumerate(acs):
        hb[5 + (idx >> 1)] |= round(15 * f) << ((idx & 1) << 2)
    return base64.b64encode(bytes(hb)).decode()

def media_hash(name, w, h):
    path = os.path.join(MEDIA, f"th_{name}_{w}x{h}.rgba")
    if not os.path.exists(path):
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", os.path.join(MEDIA, name + ".jpg"), "-vf", f"scale={w}:{h}", "-f", "rawvideo", "-pix_fmt", "rgba", path], check=True)
    return rgba_to_thumbhash(w, h, open(path, "rb").read())

HASHES = {}
for i in range(20):
    HASHES[f"land_{i}"] = media_hash(f"land_{i}", 32, 24)
    HASHES[f"port_{i}"] = media_hash(f"port_{i}", 24, 32)
for i in range(4):
    HASHES[f"pano_{i}"] = media_hash(f"pano_{i}", 32, 8)
HASHES["banner"] = media_hash("banner", 30, 10)
HASHES["sphere"] = media_hash("sphere", 32, 16)

# ---------- library ----------
HOME = (38.7223, -9.1393, "Lisbon", "Portugal")
TRIPS = [
    (datetime(2025, 4, 3), 8, 35.6762, 139.6503, "Tokyo", "Japan"),
    (datetime(2024, 7, 12), 5, 48.8566, 2.3522, "Paris", "France"),
    (datetime(2023, 10, 1), 6, 40.7128, -74.0060, "New York", "United States of America"),
    (datetime(2026, 8, 10), 3, 41.1579, -8.6291, "Porto", "Portugal"),
    (datetime(2022, 5, 20), 4, 40.4168, -3.7038, "Madrid", "Spain"),
    (datetime(2021, 9, 4), 7, 41.3874, 2.1686, "Barcelona", "Spain"),
    # Six days around Sicily, a stop a day.
    (datetime(2026, 9, 12), 1, 38.115, 13.361, "Palermo", "Italy"),
    (datetime(2026, 9, 13), 1, 38.034, 14.020, "Cefalù", "Italy"),
    (datetime(2026, 9, 14), 1, 37.852, 15.288, "Taormina", "Italy"),
    (datetime(2026, 9, 15), 1, 37.735, 15.000, "Nicolosi", "Italy"),
    (datetime(2026, 9, 16), 1, 37.065, 15.290, "Siracusa", "Italy"),
    (datetime(2026, 9, 17), 1, 37.311, 13.577, "Agrigento", "Italy"),
]
PEOPLE = [
    {"id": "11111111-1111-4111-8111-111111111111", "name": "Maya", "birthDate": "2021-05-02"},
    {"id": "22222222-2222-4222-8222-222222222222", "name": "Sam", "birthDate": "1988-02-11"},
    {"id": "33333333-3333-4333-8333-333333333333", "name": "Leo", "birthDate": None},
    {"id": "44444444-4444-4444-8444-444444444444", "name": "Ana", "birthDate": "1990-09-30"},
    {"id": "55555555-5555-4555-8555-555555555555", "name": "", "birthDate": None},
]
OCR_WORDS = ["exit", "menu", "receipt", "platform 4", "open", "coffee"]
NOW = datetime(2026, 12, 10, 18, 42, tzinfo=timezone.utc)

def uid(n):
    return f"{n:08x}-aaaa-4bbb-8ccc-{n:012x}"

ASSETS = []
def add_asset(dt_local, offset, lat, lon, city, country, n):
    kind = "IMAGE"
    if n % 17 == 0: kind = "VIDEO"
    media = ("land_" if n % 3 else "port_") + str(n % 20)
    w, h = (1600, 1200) if media.startswith("land") else (1200, 1600)
    if kind == "VIDEO": w, h = 1280, 720
    people = [p["id"] for k, p in enumerate(PEOPLE) if (n * (k + 3)) % (7 + k) == 0]
    a = {
        "id": uid(n), "n": n, "type": kind, "local": dt_local, "offset": offset,
        "utc": dt_local - timedelta(hours=offset),
        "lat": lat, "lon": lon, "city": city, "country": country, "media": media, "w": w, "h": h,
        "isFavorite": n % 13 == 0, "isTrashed": False,
        "live": uid(900000 + n) if (kind == "IMAGE" and n % 11 == 0) else None,
        "duration": 8000 if kind == "VIDEO" else None,
        "stack": (uid(800000 + n), 3) if n % 29 == 0 else None,
        "people": people,
        "ocr": OCR_WORDS[n % len(OCR_WORDS)] if n % 5 == 0 else None,
        "name": (f"IMG_{n:05d}.DNG" if n % 41 == 0 else (f"IMG_{n:05d}.MOV" if kind == "VIDEO" else f"IMG_{n:05d}.HEIC")),
        "desc": "Dinner with friends" if n % 31 == 0 else None,
    }
    ASSETS.append(a)

n = 1
day = datetime(2020, 1, 1)
trip_days = {}
for (start, days, lat, lon, city, country) in TRIPS:
    for d in range(days):
        trip_days[(start + timedelta(days=d)).date()] = (lat, lon, city, country)
end = datetime(2026, 12, 10)
while day <= end:
    recent = (end - day).days < 8
    count = random.choice([0, 0, 0, 1, 2, 3]) if not recent else random.randint(3, 8)
    if day.date() == end.date(): count = 23
    trip = trip_days.get(day.date())
    if trip: count = random.randint(8, 20)
    for k in range(count):
        if trip:
            lat, lon, city, country = trip[0] + random.uniform(-0.03, 0.03), trip[1] + random.uniform(-0.03, 0.03), trip[2], trip[3]
            offset = {"Tokyo": 9, "New York": -4, "Paris": 2, "Madrid": 2, "Barcelona": 2}.get(city, 1)
            hour = random.randint(7, 23)
        else:
            lat, lon, city, country = HOME[0] + random.uniform(-0.01, 0.01), HOME[1] + random.uniform(-0.01, 0.01), HOME[2], HOME[3]
            offset = 0
            hour = random.choice([7, 8, 12, 18, 19, 20, 21, 22, 23])
        if n % 9 == 0: lat = lon = city = country = None
        minute = random.randint(0, 59)
        dt = day.replace(hour=hour if day.date() != end.date() else min(18, 6 + k // 2), minute=minute)
        add_asset(dt.replace(tzinfo=timezone.utc), offset, lat, lon, city, country, n)
        n += 1
    day += timedelta(days=1)
# A layover, two window photos, and a different Alaska city each day.
alaska_start = datetime(2026, 11, 2, tzinfo=timezone.utc)
alaska_stops = [
    ("Anchorage", 61.22, -149.90), ("Seward", 60.10, -149.44),
    ("Talkeetna", 62.32, -150.11), ("Denali", 63.73, -148.89),
    ("Fairbanks", 64.84, -147.72),
]
states = {city: "Alaska" for city, _, _ in alaska_stops}
states["Denver"] = "Colorado"
states.update(dict.fromkeys(("Palermo", "Cefalù", "Taormina", "Nicolosi", "Siracusa", "Agrigento"), "Sicily"))
ASSETS[:] = [a for a in ASSETS if not 0 <= (a["local"].date() - alaska_start.date()).days <= 5]
for hour, lat, lon, city in [(7, 40.4, -96, None), (8, 39.86, -104.67, "Denver"),
                             (11, 39.86, -104.67, "Denver"), (12, 45.2, -111.2, None)]:
    add_asset(alaska_start.replace(hour=hour), -7, lat, lon, city, "United States", n)
    n += 1
for day_offset, (city, lat, lon) in enumerate(alaska_stops, 1):
    day = alaska_start + timedelta(days=day_offset)
    for hour in [8, 10, 13, 16]:
        add_asset(day.replace(hour=hour), -9, lat, lon, city, "United States", n)
        n += 1
for day_offset in [1, 3, 5, 6, 9, 12]:
    add_asset(alaska_start + timedelta(days=day_offset, hours=15), -9, None, None, None, None, n)
    n += 1

# Wide world: panoramas from different places and years, a 360° photo, and a wide picture without camera details.
def add_wide(media, w, h, date, offset, lat, lon, city, country, camera=True):
    global n
    add_asset(date.replace(tzinfo=timezone.utc), offset, lat, lon, city, country, n)
    ASSETS[-1].update(type="IMAGE", media=media, w=w, h=h, camera=camera, live=None, duration=None, stack=None,
                      people=[], name=f"IMG_{n:05d}.HEIC")
    n += 1

add_wide("pano_0", 4000, 1000, datetime(2021, 9, 6, 17), 2, 41.4145, 2.1527, "Barcelona", "Spain")
add_wide("pano_1", 4000, 1000, datetime(2023, 10, 3, 18), -4, 40.7003, -73.9967, "New York", "United States of America")
add_wide("pano_2", 4000, 1000, datetime(2024, 7, 14, 11), 2, 48.8867, 2.3431, "Paris", "France")
add_wide("pano_3", 4000, 1000, datetime(2026, 9, 15, 9), 2, 37.751, 14.993, "Nicolosi", "Italy")
add_wide("sphere", 4096, 2048, datetime(2025, 4, 5, 14), 9, 35.6586, 139.7454, "Tokyo", "Japan")
add_wide("banner", 3000, 1000, datetime(2024, 3, 9, 12), 0, None, None, None, None, camera=False)
# Three from one visit, two of them without a town: the app asks Apple Maps about those.
add_wide("pano_0", 4000, 1000, datetime(2024, 9, 3, 10), -8, 60.18, -149.64, None, "United States of America")
add_wide("pano_2", 4000, 1000, datetime(2024, 9, 3, 15), -8, 60.18, -149.64, None, "United States of America")
add_wide("pano_1", 4000, 1000, datetime(2024, 9, 4, 9), -8, 60.10, -149.44, "Seward", "United States of America")

# MOCK_ASSETS=30000 pads the library to that many assets, spread over 2005 → today, to test large libraries.
# It reuses the same generated media files. Extra assets have no places or trips.
if os.environ.get("MOCK_ASSETS"):
    rng = random.Random(7)
    span_days = (end - datetime(2005, 1, 1)).days
    while len(ASSETS) < int(os.environ["MOCK_ASSETS"]):
        d = datetime(2005, 1, 1) + timedelta(days=rng.randrange(span_days))
        dt = d.replace(hour=rng.randrange(7, 23), minute=rng.randrange(60), tzinfo=timezone.utc)
        add_asset(dt, 0, None, None, None, None, n)
        n += 1
ASSETS.sort(key=lambda a: a["utc"], reverse=True)
if os.environ.get("MOCK_MAX_ASSETS"): del ASSETS[int(os.environ["MOCK_MAX_ASSETS"]):]   # keep only the newest N, to test small libraries
# MOCK_STRIP=faces,gps,live removes that data, to test libraries where the matching Home spells must disappear.
STRIP = set(filter(None, os.environ.get("MOCK_STRIP", "").split(",")))
if "faces" in STRIP:
    PEOPLE = []
    for a in ASSETS: a["people"] = []
if "gps" in STRIP:
    for a in ASSETS: a["lat"] = a["lon"] = a["city"] = a["country"] = None
if "live" in STRIP:
    for a in ASSETS: a["live"] = None
BY_ID = {a["id"]: a for a in ASSETS}
LOCK = threading.Lock()
print(f"{len(ASSETS)} assets", file=sys.stderr)

def iso(dt):
    return dt.strftime("%Y-%m-%dT%H:%M:%S.000Z")

def asset_dto(a, with_people=True):
    d = {
        "id": a["id"], "type": a["type"], "fileCreatedAt": iso(a["utc"]), "localDateTime": iso(a["local"]),
        "originalFileName": a["name"], "originalMimeType": "video/mp4" if a["type"] == "VIDEO" else "image/heic",
        "isFavorite": a["isFavorite"], "isTrashed": a["isTrashed"], "livePhotoVideoId": a["live"],
        "duration": a["duration"], "width": a["w"], "height": a["h"], "thumbhash": HASHES.get(a["media"]),
        "checksum": "x", "createdAt": iso(a["utc"]), "updatedAt": iso(a["utc"]), "visibility": "timeline",
        "exifInfo": {
            "city": a["city"], "country": a["country"], "state": states.get(a["city"]), "latitude": a["lat"], "longitude": a["lon"],
            "make": "Apple" if has_camera(a) else None, "model": "iPhone 17 Pro" if has_camera(a) else None, "lensModel": "iPhone 17 Pro back camera 6.8mm f/1.78",
            "fNumber": 1.8, "exposureTime": "1/250", "iso": 64, "focalLength": 6.8, "fileSizeInByte": 2_400_000 + a["n"] * 13,
            "exifImageWidth": a["w"], "exifImageHeight": a["h"], "description": a["desc"], "timeZone": "Europe/Lisbon",
            "projectionType": "EQUIRECTANGULAR" if a["media"] == "sphere" else None,
        },
        "stack": {"id": a["stack"][0], "assetCount": a["stack"][1], "primaryAssetId": a["id"]} if a["stack"] else None,
    }
    if with_people:
        d["people"] = [person_dto(p) for p in PEOPLE if p["id"] in a["people"]]
    return d

def person_dto(p):
    return {"id": p["id"], "name": p["name"], "birthDate": p["birthDate"], "thumbnailPath": "/x", "isHidden": False,
            "isFavorite": False, "otherPeople": [], "sharedBy": [], "sharedWith": [], "updatedAt": iso(NOW)}

def month_key(a):
    return a["local"].strftime("%Y-%m-01T00:00:00.000Z")

def visible(trashed):
    return [a for a in ASSETS if a["isTrashed"] == trashed]

def face_box(a):
    if a["media"].startswith("land"): return (620, 980, 300, 720, 1600, 1200)
    if a["media"].startswith("port"): return (420, 780, 420, 840, 1200, 1600)
    return (1800, 2200, 300, 700, 4000, 1000)

def has_camera(a):
    """Every tenth photo has lost its camera details, like a photo from a chat app."""
    return a.get("camera", a["n"] % 10 != 0)

def match_filter(a, f):
    if not f: return True
    # Any one branch of `or`, and everything else.
    if "or" in f and not any(match_filter(a, branch) for branch in f["or"]): return False
    pid = f.get("personIds")
    if pid:
        if pid.get("all") and not all(p in a["people"] for p in pid["all"]): return False
        if pid.get("any") and not any(p in a["people"] for p in pid["any"]): return False
    if f.get("city", {}).get("eq") and a["city"] != f["city"]["eq"]: return False
    if f.get("state", {}).get("eq") and states.get(a["city"]) != f["state"]["eq"]: return False
    if f.get("country", {}).get("eq") and a["country"] != f["country"]["eq"]: return False
    if f.get("type", {}).get("eq") and a["type"] != f["type"]["eq"]: return False
    created = f.get("createdAt", {})
    if created.get("gte") and iso(a["utc"]) < created["gte"]: return False
    if created.get("lt") and iso(a["utc"]) >= created["lt"]: return False
    # Every mock photo has the checksum "x".
    if f.get("checksum", {}).get("in") and "x" not in f["checksum"]["in"]: return False
    t = f.get("takenAt")
    if t:
        if t.get("gte") and iso(a["utc"]) < t["gte"][:19] + ".000Z": return False
        if t.get("lt") and iso(a["utc"]) >= t["lt"][:19] + ".000Z": return False
    if f.get("originalFileName", {}).get("like") and f["originalFileName"]["like"].lower() not in a["name"].lower(): return False
    if f.get("description", {}).get("like") and (not a["desc"] or f["description"]["like"].lower() not in a["desc"].lower()): return False
    mk = f.get("make")
    if mk and "ne" in mk and mk["ne"] is None and not has_camera(a): return False
    if f.get("ocr", {}).get("matches") and (not a["ocr"] or f["ocr"]["matches"].lower() not in a["ocr"]): return False
    return True

class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, fmt, *args):
        if os.environ.get("MOCK_LOG"): sys.stderr.write("%s\n" % (fmt % args))

    def send_json(self, obj, code=200):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def send_bad_request(self, message):
        self.send_json({"message": message, "error": "Bad Request", "statusCode": 400}, 400)

    def send_file(self, path, mime):
        size = os.path.getsize(path)
        rng = self.headers.get("Range")
        with open(path, "rb") as fh:
            if rng:
                m = re.match(r"bytes=(\d+)-(\d*)", rng)
                start = int(m.group(1)); end = int(m.group(2)) if m.group(2) else size - 1
                end = min(end, size - 1)
                fh.seek(start); data = fh.read(end - start + 1)
                self.send_response(206)
                self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
            else:
                data = fh.read()
                self.send_response(200)
            self.send_header("Content-Type", mime)
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Content-Disposition", f'attachment; filename="{os.path.basename(path)}"')
            self.end_headers()
            self.wfile.write(data)

    def body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(n) or b"{}") if n else {}

    def authed(self, path):
        if path in ("/api/server/ping", "/api/server/version", "/api/server/features"): return True
        key = self.headers.get("x-api-key")
        if key not in KEYS:
            self.send_json({"message": "Invalid API key", "statusCode": 401}, 401)
            return False
        granted = KEYS[key]
        if granted is not None:
            need = next((p for m, rx, p in ROUTE_PERMISSIONS if m == self.command and re.match(rx, path)), None)
            if need and need not in granted:
                self.send_json({"message": f"Missing required permission: {need}", "error": "Forbidden", "statusCode": 403}, 403)
                return False
        return True

    def do_GET(self): self.route("GET")
    def do_POST(self): self.route("POST")
    def do_PUT(self): self.route("PUT")
    def do_DELETE(self): self.route("DELETE")

    def route(self, method):
        u = urlparse(self.path); path = u.path; q = {k: v[0] for k, v in parse_qs(u.query).items()}
        if not self.authed(path): return
        try:
            self.handle_route(method, path, q)
        except BrokenPipeError:
            pass
        except Exception as e:
            import traceback; traceback.print_exc()
            self.send_json({"message": str(e)}, 500)

    def handle_route(self, method, path, q):
        if path == "/api/server/ping": return self.send_json({"res": "pong"})
        if path == "/api/server/version": return self.send_json({"major": 3, "minor": 4, "patch": 2, "prerelease": None, "featureLevel": 1})
        if path == "/api/server/features": return self.send_json({k: True for k in ["facialRecognition", "map", "ocr", "reverseGeocoding", "search", "smartSearch", "trash", "backups", "configFile", "duplicateDetection", "email", "importFaces", "oauth", "oauthAutoLaunch", "passwordLogin", "realtimeTranscoding", "sidecar"]})
        if path == "/api/users/me": return self.send_json({"id": "u1", "name": "Tester", "email": "t@example.com", "isAdmin": True})
        if path == "/api/timeline/buckets":
            trashed = q.get("isTrashed") == "true"
            pid = q.get("personId")
            counts = {}
            for a in visible(trashed):
                if pid and pid not in a["people"]: continue
                counts[month_key(a)] = counts.get(month_key(a), 0) + 1
            return self.send_json([{"timeBucket": k, "count": v} for k, v in sorted(counts.items(), reverse=True)])
        if path == "/api/timeline/bucket":
            trashed = q.get("isTrashed") == "true"
            items = [a for a in visible(trashed) if month_key(a) == q["timeBucket"]]
            cols = {k: [] for k in ["id", "fileCreatedAt", "createdAt", "localOffsetHours", "isImage", "isFavorite", "isTrashed", "ratio", "duration", "livePhotoVideoId", "thumbhash", "ownerId", "projectionType", "visibility", "city", "country", "latitude", "longitude", "stack"]}
            for a in items:
                cols["id"].append(a["id"]); cols["fileCreatedAt"].append(iso(a["utc"])); cols["createdAt"].append(iso(a["utc"]))
                cols["localOffsetHours"].append(a["offset"]); cols["isImage"].append(a["type"] == "IMAGE")
                cols["isFavorite"].append(a["isFavorite"]); cols["isTrashed"].append(a["isTrashed"])
                cols["ratio"].append(a["w"] / a["h"]); cols["duration"].append(a["duration"]); cols["livePhotoVideoId"].append(a["live"])
                cols["thumbhash"].append(HASHES.get(a["media"])); cols["ownerId"].append("u1")
                cols["projectionType"].append("EQUIRECTANGULAR" if a["media"] == "sphere" else None); cols["visibility"].append("timeline")
                cols["city"].append(a["city"]); cols["country"].append(a["country"]); cols["latitude"].append(a["lat"]); cols["longitude"].append(a["lon"])
                cols["stack"].append([a["stack"][0], str(a["stack"][1])] if a["stack"] else None)
            return self.send_json(cols)
        m = re.match(r"^/api/assets/([^/]+)/thumbnail$", path)
        if m:
            a = BY_ID.get(m.group(1)) or {"media": "land_0"}
            size = q.get("size", "thumbnail")
            prefix = {"thumbnail": "t_", "preview": "p_"}.get(size, "")
            return self.send_file(os.path.join(MEDIA, prefix + a["media"] + ".jpg"), "image/jpeg")
        m = re.match(r"^/api/assets/([^/]+)/original$", path)
        if m:
            a = BY_ID.get(m.group(1))
            if a and a["type"] == "VIDEO": return self.send_file(os.path.join(MEDIA, "video.mp4"), "video/mp4")
            return self.send_file(os.path.join(MEDIA, (a or {"media": "land_0"})["media"] + ".jpg"), "image/jpeg")
        m = re.match(r"^/api/assets/([^/]+)/video/playback$", path)
        if m:
            vid = m.group(1)
            return self.send_file(os.path.join(MEDIA, "video.mp4" if vid in BY_ID else "live.mp4"), "video/mp4")
        m = re.match(r"^/api/assets/([^/]+)$", path)
        if m and method == "GET":
            a = BY_ID.get(m.group(1))
            return self.send_json(asset_dto(a)) if a else self.send_json({"message": "not found"}, 404)
        if path == "/api/assets" and method == "DELETE":
            b = self.body()
            with LOCK:
                for i in b["ids"]:
                    a = BY_ID.get(i)
                    if not a: continue
                    if b.get("force"):
                        ASSETS.remove(a); BY_ID.pop(i)
                    else:
                        a["isTrashed"] = True
            self.send_response(204); self.send_header("Content-Length", "0"); self.end_headers(); return
        if path == "/api/assets" and method == "PUT":
            b = self.body()
            for i in b["ids"]:
                if i in BY_ID and "isFavorite" in b: BY_ID[i]["isFavorite"] = b["isFavorite"]
            self.send_response(204); self.send_header("Content-Length", "0"); self.end_headers(); return
        if path == "/api/faces":
            a = BY_ID.get(q["id"])
            if not a: return self.send_json([])
            x1, x2, y1, y2, w, h = face_box(a)
            out = []
            for k, pid in enumerate(a["people"][:2]):
                dx = k * 420 if x2 + k * 420 < w else -k * 420
                out.append({"id": uid(700000 + a["n"] * 3 + k), "boundingBoxX1": x1 + dx, "boundingBoxX2": x2 + dx, "boundingBoxY1": y1, "boundingBoxY2": y2,
                            "imageWidth": w, "imageHeight": h, "sourceType": "machine-learning", "person": person_dto(next(p for p in PEOPLE if p["id"] == pid))})
            return self.send_json(out)
        m = re.match(r"^/api/stacks/([^/]+)$", path)
        if m:
            sid = m.group(1)
            primary = next((a for a in ASSETS if a["stack"] and a["stack"][0] == sid), None)
            if not primary: return self.send_json({"message": "nf"}, 404)
            i = ASSETS.index(primary)
            items = [primary] + ASSETS[i + 1:i + 3]
            return self.send_json({"id": sid, "primaryAssetId": primary["id"], "assets": [asset_dto(x) for x in items]})
        if path == "/api/trash/restore":
            c = 0
            for a in ASSETS:
                if a["isTrashed"]: a["isTrashed"] = False; c += 1
            return self.send_json({"count": c})
        if path == "/api/trash/restore/assets":
            ids = self.body()["ids"]
            for i in ids:
                if i in BY_ID: BY_ID[i]["isTrashed"] = False
            return self.send_json({"count": len(ids)})
        if path == "/api/trash/empty":
            with LOCK:
                gone = [a for a in ASSETS if a["isTrashed"]]
                for a in gone: ASSETS.remove(a); BY_ID.pop(a["id"])
            return self.send_json({"count": len(gone)})
        if path == "/api/search/smart":
            b = self.body()
            # As in 3.4.2: words win over `queryAssetId`, and one of the two has to be there.
            query, like = b.get("query"), None
            if not query:
                if not b.get("queryAssetId"):
                    return self.send_bad_request("Either `query` or `queryAssetId` must be set")
                like = BY_ID.get(b["queryAssetId"])
                if not like: return self.send_bad_request("Not found or no asset.read access")
                if "embeddings" in STRIP: return self.send_bad_request(f"Asset {like['id']} has no embedding")
            rnd = random.Random(query or like["id"])
            pool = [a for a in visible(False) if match_filter(a, b.get("filter"))]
            rnd.shuffle(pool)
            # The photo itself is the closest one to it.
            if like in pool:
                pool.remove(like); pool.insert(0, like)
            items = pool[: b.get("size", 100)]
            return self.send_json({"albums": {"total": 0, "count": 0, "items": [], "facets": []},
                                   "assets": {"total": len(items), "count": len(items), "items": [asset_dto(a, False) for a in items], "facets": [], "nextCursor": None, "nextPage": None}})
        if path == "/api/search/metadata":
            b = self.body()
            pool = [a for a in visible(False) if match_filter(a, b.get("filter"))]
            order = b.get("orderBy") or {}
            pool.sort(key=lambda a: a["local"], reverse=order.get("direction", "desc") == "desc")
            off = json.loads(base64.urlsafe_b64decode(b["cursor"] + "==")).get("offset", 0) if b.get("cursor") else 0
            size = b.get("size", 250)
            items = pool[off: off + size]
            nxt = base64.urlsafe_b64encode(json.dumps({"offset": off + size}).encode()).decode().rstrip("=") if off + size < len(pool) else None
            return self.send_json({"albums": {"total": 0, "count": 0, "items": [], "facets": []},
                                   "assets": {"total": len(pool), "count": len(items), "items": [asset_dto(a, b.get("withPeople", False)) for a in items], "facets": [], "nextCursor": nxt, "nextPage": None}})
        if path == "/api/search/suggestions":
            t = q.get("type")
            if t == "city":
                state = q.get("state")
                return self.send_json(sorted({a["city"] for a in ASSETS if a["city"] and (not state or states.get(a["city"]) == state)}))
            if t == "state": return self.send_json(sorted({states[a["city"]] for a in ASSETS if a["city"] in states}))
            if t == "country": return self.send_json(sorted({a["country"] for a in ASSETS if a["country"]}))
            return self.send_json([])
        if path == "/api/people":
            return self.send_json({"total": len(PEOPLE), "hidden": 0, "hasNextPage": False, "people": [person_dto(p) for p in PEOPLE]})
        m = re.match(r"^/api/people/([^/]+)/thumbnail$", path)
        if m:
            k = next((i for i, p in enumerate(PEOPLE) if p["id"] == m.group(1)), 0)
            return self.send_file(os.path.join(MEDIA, f"t_port_{k * 3 % 20}.jpg"), "image/jpeg")
        m = re.match(r"^/api/people/([^/]+)/statistics$", path)
        if m:
            return self.send_json({"assets": sum(1 for a in ASSETS if m.group(1) in a["people"] and not a["isTrashed"])})
        if path == "/api/map/markers":
            out = []
            for a in visible(False):
                if a["lat"] is None: continue
                if q.get("fileCreatedAfter") and iso(a["utc"]) < q["fileCreatedAfter"]: continue
                if q.get("fileCreatedBefore") and iso(a["utc"]) > q["fileCreatedBefore"]: continue
                out.append({"id": a["id"], "lat": a["lat"], "lon": a["lon"], "city": a["city"], "country": a["country"], "state": None})
            return self.send_json(out)
        if path == "/api/map/reverse-geocode":
            lat, lon = float(q["lat"]), float(q["lon"])
            best = min([HOME[:4]] + [(t[2], t[3], t[4], t[5]) for t in TRIPS], key=lambda c: (c[0] - lat) ** 2 + (c[1] - lon) ** 2)
            return self.send_json([{"city": best[2], "country": best[3], "state": None}])
        self.send_json({"message": f"no route {method} {path}"}, 404)

if __name__ == "__main__":
    port = int(os.environ.get("PORT", "2283"))
    ThreadingHTTPServer(("0.0.0.0", port), H).serve_forever()
