#!/usr/bin/env python3
"""Makes the sample library ("Try with sample photos") from a folder of photos.

    python3 make.py <folder with the photos> [name ...]

Writes SpellBook/Samples/Media: HEIC photos without metadata, the moving part of the Live Photos, a few short videos made
from photos, and sample-library.json, which `SampleServer` reads. With names, only those photos are made again and the
rest stays; the folder then needs only their files. Needs macOS (sips), ffmpeg and exiftool.
"""
import base64, json, math, os, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

SOURCE, ONLY = sys.argv[1], sys.argv[2:]
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../SpellBook/Samples/Media")

# key: city, state, country, latitude, longitude, hours from GMT. The middle of a town or park, not where a photo was taken.
PLACES = {
    "sarasota": ("Sarasota", "Florida", "United States of America", 27.27, -82.55, -5),
    "clearwater": ("Clearwater", "Florida", "United States of America", 27.98, -82.83, -4),
    "tampa": ("Tampa", "Florida", "United States of America", 27.95, -82.46, -4),
    "augustine": ("St. Augustine", "Florida", "United States of America", 29.86, -81.27, -5),
    "vegas": ("Las Vegas", "Nevada", "United States of America", 36.11, -115.17, -8),
    "boston": ("Boston", "Massachusetts", "United States of America", 42.36, -71.05, -4),
    "chicago": ("Chicago", "Illinois", "United States of America", 41.89, -87.62, -5),
    "newyork": ("New York", "New York", "United States of America", 40.70, -74.02, -4),
    "niagara": ("Niagara Falls", "New York", "United States of America", 43.08, -79.07, -4),
    "acadia": ("Bar Harbor", "Maine", "United States of America", 44.35, -68.22, -4),
    "smoky": ("Gatlinburg", "Tennessee", "United States of America", 35.65, -83.50, -4),
    "grandfather": ("Linville", "North Carolina", "United States of America", 36.10, -81.83, -5),
    "colorado": ("Grand Junction", "Colorado", "United States of America", 39.06, -108.70, -7),
    "ouray": ("Ouray", "Colorado", "United States of America", 38.02, -107.67, -7),
    "quebec": ("Quebec City", "Quebec", "Canada", 46.89, -71.15, -4),
    "anchorage": ("Anchorage", "Alaska", "United States of America", 61.18, -149.85, -8),
    "palmer": ("Palmer", "Alaska", "United States of America", 61.78, -147.75, -8),
    "seward": ("Seward", "Alaska", "United States of America", 59.90, -149.60, -8),
    "denali": ("Denali", "Alaska", "United States of America", 63.60, -149.80, -8),
    "cloudland": ("Rising Fawn", "Georgia", "United States of America", 34.84, -85.48, -5),
    "fairbanks": ("Fairbanks", "Alaska", "United States of America", 64.90, -147.80, -8),
}

# file name without extension: place, extra words for search, options.
# Options: date (when the file has none), yearsAgo (today's date, that many years ago), daysAgo, time ("HH:MM", with
# those two), taken (instead of the file's own date), favorite, crop (left, top, width and height, as parts of the photo).
# A Live Photo is a photo with a .mov of the same name next to it. `taken` is for photos newer than 2025: the app moves all
# dates along from that year, so they have to be written as if they were from 2025.
PHOTOS = {
    "alligator-in-backyard": (None, "animal reptile home", dict(daysAgo=9)),
    "ant": (None, "insect animal macro", dict(daysAgo=1, time="10:20", crop=(.33, .23, .66, .66))),
    "beach-at-clearwater": ("clearwater", "sunset ocean sea night", {}),
    "beach-at-pier": (None, "sunset ocean sea sky", dict(daysAgo=6)),
    "beach-at-st-augustine": ("augustine", "sunrise ocean sea silhouette", {}),
    "beach-siesta-key-sunset-2": ("sarasota", "ocean sea crowd silhouette", dict(favorite=1)),
    "beach-siesta-key-sunset": ("sarasota", "ocean sea", {}),
    "beach-siesta-key": ("sarasota", "ocean sea waves clouds", dict(yearsAgo=4)),
    "bee-on-flower": (None, "insect animal macro purple garden", dict(yearsAgo=1, time="11:05", favorite=1)),
    "bellagio-fountain": ("vegas", "night water lights city", {}),
    "birds-at-siesta-key-beach": ("sarasota", "animal ocean sea sun", dict(yearsAgo=5)),
    "Black-billed Magpie": ("denali", "bird animal", {}),
    "boston-skyline": ("boston", "city ocean harbor clouds", {}),
    "brown-pelicans": ("sarasota", "bird animal tree", dict(yearsAgo=3)),
    "caribou": ("denali", "animal wildlife deer", dict(favorite=1)),
    "chicago-from-highrise": ("chicago", "city skyline lake", dict(favorite=1)),
    "chinese-latterns": (None, "lanterns night lights festival", {}),
    "christmas-tree-2": (None, "night lights holiday", {}),
    "christmas-tree": (None, "night lights holiday", dict(date="2024-12-22 19:40")),
    "colorful-sky-2": (None, "sunset clouds water", dict(yearsAgo=2)),
    "colorful-sky-at-pier": (None, "sunset clouds ocean sea", dict(yearsAgo=7)),
    "colorful-sky-at-siesta-key-beach": ("sarasota", "sunset ocean sea", {}),
    "colorful-sky": (None, "sunset clouds ocean sea", {}),
    "cougar-at-grandfather-mountain": ("grandfather", "animal wildlife cat", {}),
    "dolphin-1": ("sarasota", "animal ocean sea", {}),
    "dolphin-2": ("sarasota", "animal ocean sea", {}),
    "dolphin-3": ("sarasota", "animal ocean sea", dict(favorite=1)),
    "drone-balle-girl": (None, "ballet show night lights", {}),
    "drone-raindeer": (None, "reindeer show night lights holiday", {}),
    "drone-swan-2": (None, "show night lights bird", dict(daysAgo=3, time="20:42")),
    "drone-swan": (None, "show night lights bird", dict(daysAgo=3, time="20:44")),
    "fall-colors": ("smoky", "autumn trees forest", {}),
    "fireweed": ("denali", "flower purple mountain", dict(favorite=1)),
    "fireworks-2": (None, "night lights", dict(date="2013-07-04 21:20")),
    "fireworks-3": (None, "night lights", dict(date="2013-07-04 21:26")),
    "fireworks": (None, "night lights new year", {}),
    "flower-2": ("anchorage", "orange marigold garden", {}),
    "flower-3": ("anchorage", "purple cabbage garden", {}),
    "flower-4": (None, "yellow garden", dict(daysAgo=2)),
    "flower": ("anchorage", "orange garden", {}),
    "glacier-at-alaska-2": ("palmer", "ice snow lake", {}),
    "glacier-at-alaska-3": ("palmer", "ice snow lake", {}),
    "glacier-at-alaska-4": ("palmer", "ice hikers fog", {}),
    "glacier-at-alaska-5": ("palmer", "ice snow fog", {}),
    "glacier-at-alaska-6": ("anchorage", "ice snow mountain", dict(favorite=1)),
    "glacier-at-alaska-7": ("anchorage", "iceberg ice lake mountain", {}),
    "glacier-at-alaska": ("seward", "ice ocean sea", {}),
    "great-blue-heron-2": ("sarasota", "bird animal night", {}),
    "great-blue-heron": ("quebec", "bird animal creek", {}),
    "horse": (None, "animal red decorated", dict(favorite=1)),
    "lake-at-acadia": ("acadia", "water rocks park", dict(favorite=1)),
    "landscape-of-alaska": ("fairbanks", "panorama tundra mountain", {}),
    "lifegaurd-lookout-at-siesta-key-beach": ("sarasota", "lifeguard sunset evening", {}),
    "lionfish": ("vegas", "fish animal aquarium stripes", {}),
    "mountain-at-alaska-10": ("seward", "ocean sea ice", {}),
    "mountain-at-alaska-2": ("fairbanks", "river snow", {}),
    "mountain-at-alaska-3": ("fairbanks", "road car truck", {}),
    "mountain-at-alaska-4": ("fairbanks", "road forest", {}),
    "mountain-at-alaska-5": ("fairbanks", "road forest", {}),
    "mountain-at-alaska-6": ("denali", "clouds green", {}),
    "mountain-at-alaska-7": ("denali", "clouds lake", {}),
    "mountain-at-alaska-8": ("denali", "river clouds", {}),
    "mountain-at-alaska-9": ("denali", "river creek", {}),
    "mountain-at-alaska": ("fairbanks", "river creek", dict(favorite=1)),
    "mountain-at-colorado-2": ("colorado", "canyon red rocks", {}),
    "mountain-at-colorado-3": ("colorado", "canyon snow", {}),
    "mountain-at-colorado-4": ("colorado", "canyon rocks", {}),
    "mountain-at-colorado": ("colorado", "canyon red rocks", dict(favorite=1)),
    "mountain-at-smoky-2": ("smoky", "fog frost forest", {}),
    "mountain-at-smoky": ("smoky", "road autumn", {}),
    "new-york-from-plane": ("newyork", "city skyline airplane", {}),
    "new-york-skyline": ("newyork", "city night lights", dict(favorite=1)),
    "niagara falls": ("niagara", "waterfall water", {}),
    "northern-lights-2": ("fairbanks", "aurora night green", {}),
    "northern-lights-3": ("fairbanks", "aurora night green", {}),
    "northern-lights-4": ("fairbanks", "aurora night green", dict(favorite=1)),
    "northern-lights-5": ("fairbanks", "aurora night green", {}),
    "northern-lights-6": ("fairbanks", "aurora night green", {}),
    "northern-lights": ("fairbanks", "aurora night green", {}),
    "peacocks": ("tampa", "peacock bird animal blue green", dict(taken="2025-06-26 19:56")),
    "plane-show": (None, "airplane sky evening silhouette", {}),
    "red-leaf": ("niagara", "plant garden autumn", {}),
    "road-alaska": ("fairbanks", "black and white", {}),
    "rose": ("anchorage", "flower red garden", {}),
    "sea-lion-2": ("seward", "animal ocean sea rocks", {}),
    "sea-lion": ("seward", "animal ocean sea rocks", {}),
    "snow-climber-at-colorado": ("ouray", "ice winter climbing", {}),
    "stoney-beach-at-acadia": ("acadia", "ocean sea rocks", {}),
    "stormy-at-siesta-key-beach": ("sarasota", "storm clouds ocean sea", {}),
    "sunrise-at-st-augustine-beach": ("augustine", "ocean sea", {}),
    "sunset-at-pier-2": (None, "ocean sea sun", dict(favorite=1)),
    "sunset-at-pier": (None, "ocean sea sun", {}),
    "sunset-at-smoky-mountain-2": ("smoky", "trees sun", dict(stackedOn="sunset-at-smoky-mountain")),
    "sunset-at-smoky-mountain": ("smoky", "trees sun", dict(favorite=1)),
    "tampa-from-plane": ("tampa", "city night lights airplane", {}),
    "turtle-in-backyard": (None, "animal reptile home", dict(daysAgo=5)),
    "vegas-from-highrise": ("vegas", "city skyline desert", {}),
    "vegas-sign": ("vegas", "city night lights", {}),
    "waterfall-at-cloudland-canyon": ("cloudland", "water autumn rocks", dict(taken="2025-11-27 13:37")),
    "waterfall-at-quebec": ("quebec", "water", dict(favorite=1)),
    "yellow-leaves": ("fairbanks", "autumn plant", {}),
}
TYPOS = {"latterns": "lanterns", "lifegaurd": "lifeguard", "balle girl": "ballet dancer", "raindeer": "reindeer"}
# Wide crops, for Wide world: file, from which part of its height.
PANORAMAS = {"boston-skyline": .28, "new-york-skyline": .33, "mountain-at-colorado": .22, "chicago-from-highrise": .20}
# Videos: a slow move across a photo.
VIDEOS = ["niagara falls", "northern-lights-4", "stormy-at-siesta-key-beach", "sunset-at-pier-2"]


def run(*a): subprocess.run(a, check=True, stdout=subprocess.DEVNULL, stdin=subprocess.DEVNULL)

def slug(s): return re.sub(r"[^a-z0-9]+", "-", s.lower())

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

def thumbhash(path, w, h):
    s = 32 / max(w, h)
    tw, th = max(1, round(w * s)), max(1, round(h * s))
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-vf", f"scale={tw}:{th}", "-frames:v", "1",
                          "-f", "rawvideo", "-pix_fmt", "rgba", "-"], check=True, capture_output=True, stdin=subprocess.DEVNULL).stdout
    return rgba_to_thumbhash(tw, th, raw)

def size(path):
    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", path], check=True, capture_output=True, text=True).stdout
    return tuple(int(re.search(rf"{k}: (\d+)", out).group(1)) for k in ("pixelWidth", "pixelHeight"))

def heic(source, name):
    out = os.path.join(OUT, f"sample-{name}.heic")
    run("sips", "-s", "format", "heic", "-s", "formatOptions", "60", source, "--out", out)
    run("exiftool", "-q", "-overwrite_original", "-all=", "--icc_profile:all", out)

def clip(source, name, w, h, seconds):
    """The photo with a slow move from left to right."""
    k = 1280 / max(w, h)
    cw, ch = int(w * k) // 2 * 2, int(h * k) // 2 * 2
    move = f"scale={int(cw * 2.16) // 2 * 2}:-2:flags=lanczos,crop={cw * 2}:{ch * 2}:x='(iw-ow)*t/{seconds}':y='(ih-oh)/2',scale={cw}:{ch}"
    out = os.path.join(OUT, f"sample-{name}.mp4")
    run("ffmpeg", "-loglevel", "error", "-y", "-loop", "1", "-framerate", "30", "-t", str(seconds), "-i", source, "-vf", move,
        "-c:v", "libx264", "-crf", "27", "-preset", "slow", "-pix_fmt", "yuv420p", "-threads", "2", "-map_metadata", "-1",
        "-movflags", "+faststart", out)
    return cw, ch

def upright(source, out, crop):
    """The photo the right way up, no larger than the others, and cropped. (Removing the metadata would turn it.)"""
    turned = subprocess.run(["exiftool", "-n", "-s3", "-Orientation", source], check=True, capture_output=True, text=True).stdout.strip()
    run("sips", "-s", "format", "png", "-r", {"3": "180", "6": "90", "8": "270"}.get(turned, "0"), source, "--out", out)
    run("exiftool", "-q", "-overwrite_original", "-Orientation=", out)
    w, h = size(out)
    x, y, cw, ch = crop
    if crop != WHOLE: run("sips", "-c", str(round(h * ch)), str(round(w * cw)), "--cropOffset", str(round(h * y)), str(round(w * x)), out)
    run("sips", "-Z", "1600", out)

def moving_part(source, name, crop):
    """The clip of a Live Photo, without sound."""
    x, y, w, h = crop
    run("ffmpeg", "-loglevel", "error", "-y", "-i", source, "-an", "-vf",
        f"crop=iw*{w}:ih*{h}:iw*{x}:ih*{y},scale=1280:1280:force_original_aspect_ratio=decrease:force_divisible_by=2:flags=lanczos,fps=30",
        "-c:v", "libx264", "-crf", "27", "-preset", "slow", "-pix_fmt", "yuv420p", "-threads", "2", "-map_metadata", "-1",
        "-movflags", "+faststart", os.path.join(OUT, f"sample-{name}-live.mp4"))

WHOLE = (0, 0, 1, 1)

def make(item):
    kind, stem = item
    place, words, opt = PHOTOS[stem]
    source = FILES[stem]
    title = re.sub(r"[-\s]*\d*$", "", stem).replace("-", " ")
    for wrong, right in TYPOS.items(): title = title.replace(wrong, right)
    name = slug(stem)
    a = {"id": name, "words": (title + " " + words).lower().split(), "title": title[0].upper() + title[1:], "place": place}
    stamp = opt.get("taken") or opt.get("date") or TAKEN.get(stem)
    if "yearsAgo" in opt or "daysAgo" in opt:
        for k in ("yearsAgo", "daysAgo"):
            if k in opt: a[k] = opt[k]
        a["time"] = opt.get("time") or stamp[11:16]
    else:
        a["taken"] = stamp[:16]
    with tempfile.TemporaryDirectory() as tmp:
        if stem in CLIPS or "crop" in opt:
            source = os.path.join(tmp, "u.png")
            upright(FILES[stem], source, opt.get("crop", WHOLE))
        w, h = size(source)
        if kind == "photo":
            if opt.get("favorite"): a["favorite"] = True
            if opt.get("stackedOn"): a["stackedOn"] = slug(opt["stackedOn"])
            if stem in CLIPS:
                moving_part(CLIPS[stem], name, opt.get("crop", WHOLE)); a["live"] = True
        elif kind == "panorama":
            a["id"] = name = name + "-wide"
            ph = round(w / 2.8)
            cropped = os.path.join(tmp, "p.png")
            run("ffmpeg", "-loglevel", "error", "-y", "-i", source, "-vf", f"crop={w}:{ph}:0:{round(h * PANORAMAS[stem])}", "-frames:v", "1", cropped)
            source, h = cropped, ph
            a["words"].append("panorama")
        else:
            a["id"] = name = name + "-video"
            w, h = clip(source, name, w, h, 6)
            a["video"] = 6000
            frame = os.path.join(tmp, "f.png")
            run("ffmpeg", "-loglevel", "error", "-y", "-i", os.path.join(OUT, f"sample-{name}.mp4"), "-frames:v", "1", frame)
            source = frame
        heic(source, name)
        a.update(width=w, height=h, thumbhash=thumbhash(source, w, h))
    return a

FILES = {os.path.splitext(f)[0]: os.path.join(SOURCE, f) for f in sorted(os.listdir(SOURCE)) if f.lower().endswith((".jpg", ".jpeg", ".heic"))}
CLIPS = {os.path.splitext(f)[0]: os.path.join(SOURCE, f) for f in sorted(os.listdir(SOURCE)) if f.lower().endswith(".mov")}
missing = set(ONLY) - (set(FILES) & set(PHOTOS)) if ONLY else set(FILES) ^ set(PHOTOS)
if missing: sys.exit(f"In only one of the folder and PHOTOS: {sorted(missing)}")
rows = json.loads(subprocess.run(["exiftool", "-q", "-j", "-d", "%Y-%m-%d %H:%M", "-DateTimeOriginal", SOURCE], check=True, capture_output=True).stdout)
TAKEN = {os.path.splitext(os.path.basename(r["SourceFile"]))[0]: r["DateTimeOriginal"] for r in rows if "DateTimeOriginal" in r}

jobs = [("photo", s) for s in PHOTOS] + [("panorama", s) for s in PANORAMAS] + [("video", s) for s in VIDEOS]
order = [slug(s) + {"photo": "", "panorama": "-wide", "video": "-video"}[k] for k, s in jobs]
kept = {}
os.makedirs(OUT, exist_ok=True)
if ONLY:
    jobs = [j for j in jobs if j[1] in ONLY]
    with open(os.path.join(OUT, "sample-library.json")) as f: kept = {p["id"]: p for p in json.load(f)["photos"]}
else:
    for f in os.listdir(OUT):
        if f.startswith("sample-"): os.remove(os.path.join(OUT, f))
with ThreadPoolExecutor(4) as pool: kept.update((p["id"], p) for p in pool.map(make, jobs))
photos = [kept[i] for i in order if i in kept]
library = {
    "places": {k: dict(zip(("city", "state", "country", "lat", "lon", "offset"), v)) for k, v in PLACES.items()},
    "photos": photos,
}
with open(os.path.join(OUT, "sample-library.json"), "w") as f: json.dump(library, f, indent=1, ensure_ascii=False)
print(len(photos), "photos and videos")
