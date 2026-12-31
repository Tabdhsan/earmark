"""Fake Audiobookshelf server: made-up books, silent audio. Temporary evidence harness."""
import json, os, re, struct, subprocess, sys, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
RATE = 8000
def wav(sec):
    n = RATE * sec
    return b"RIFF" + struct.pack("<I", 36 + n) + b"WAVEfmt " + struct.pack("<IHHIIHH", 16, 1, 1, RATE, RATE, 1, 8) + b"data" + struct.pack("<I", n) + b"\x80" * n
FILES = [600, 900, 1200]  # 45 minutes over 3 files
AUDIO = {f"f{i}": wav(d) for i, d in enumerate(FILES)}
def png(r, g, b, n=300):
    row = b"\0" + bytes((r, g, b)) * n
    c = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + c(b"IHDR", struct.pack(">IIBBBBB", n, n, 8, 2, 0, 0, 0)) + c(b"IDAT", zlib.compress(row * n)) + c(b"IEND", b"")
TITLES = ["Opening Credits", "The Harbour", "A Letter Arrives", "Low Tide", "The Lighthouse Keeper's Very Long and Winding Account of the Storm", "Salt and Rope", "Northbound", "The Lantern", "Fog", "What the Gulls Knew", "Homeward", "End Credits"]
LENS = [60, 240, 300, 200, 250, 220, 280, 230, 260, 300, 300, 60]
chapters, t = [], 0
for i, (n, d) in enumerate(zip(TITLES, LENS)):
    chapters.append({"id": i, "start": t, "end": t + d, "title": n}); t += d
def book(id, title, author, ch, full):
    m = {"coverPath": "x", "duration": sum(FILES), "metadata": {"title": title, "authorName": author, "narratorName": "Test Narrator", "seriesName": "", "description": "A made-up book for testing. A ferry pilot inherits a lighthouse, a debt and a box of unsent letters, and has one winter to work out which of them matters. Told over twelve chapters by a narrator who may not be telling all of it."}}
    if full: m |= {"chapters": ch, "audioFiles": [{"index": i + 1, "ino": f"f{i}", "duration": d, "metadata": {"filename": f"{i}.wav"}} for i, d in enumerate(FILES)]}
    return {"id": id, "media": m}
BOOKS = {"b1": ("Saltwater Road", "Ada Example", chapters), "b2": ("No Chapters Here", "Bo Example", [])}
for i, n in enumerate(["The Paper Orchard", "Nine Quiet Rooms", "Under Glass Mountain", "A Map of Tides", "The Clockmaker's Daughter-in-Law", "Winter Ferry", "Small Hours"]): BOOKS[f"b{i + 3}"] = (n, "Cy Example", chapters)
COLORS = {k: ((40 + 47 * i) % 160 + 30, (90 + 71 * i) % 140 + 30, (120 + 33 * i) % 150 + 30) for i, k in enumerate(BOOKS)}
PROG = {"b1": 400.0}
def prog(id): return {"libraryItemId": id, "currentTime": PROG[id], "duration": sum(FILES), "progress": PROG[id] / sum(FILES), "isFinished": False}
def user(): return {"id": "u", "username": "tester", "token": "t", "mediaProgress": [prog(i) for i in PROG]}
def simctl(*a):
    r = subprocess.run(["xcrun", "simctl", *a], capture_output=True, text=True); print("SIMCTL", *a, r.returncode, r.stderr.strip()[-200:], flush=True); return r.stdout
def displays():
    """Built-in panels as {width: port UUID}. UUIDs change every boot, sizes don't."""
    out = {}
    for port in simctl("io", os.environ["SIM"], "enumerate").split("Port:"):
        u, w = re.search(r"UUID: (\S+)", port), re.search(r"Default width: (\d+)", port)
        if u and w: out[int(w[1])] = u[1]
    return out
class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def out(self, body, ctype="application/json", code=200, extra={}):
        if not isinstance(body, bytes): body = json.dumps(body).encode()
        self.send_response(code); self.send_header("Content-Type", ctype); self.send_header("Content-Length", str(len(body)))
        for k, v in extra.items(): self.send_header(k, v)
        self.end_headers()
        try: self.wfile.write(body)
        except OSError: pass
    def body(self): return json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
    def do_POST(self): self.body(); self.out({"user": user()})
    def do_PATCH(self):
        b = self.body(); id = self.path.split("/")[-1]; PROG[id] = b["currentTime"]
        print("PROGRESS", id, round(b["currentTime"], 1), flush=True); self.out({})
    def do_GET(self):
        p = self.path.split("?")[0]
        if p == "/reset": PROG.clear(); PROG["b1"] = 400.0; return self.out({})
        if m := re.fullmatch(r"/sim/(set|orient)/([\w.-]+)", p): simctl("spawn", os.environ["SIM"], "/tmp/duo_fold", m[1], m[2]); return self.out({})
        if m := re.fullmatch(r"/shot/(\d+)/([\w-]+)", p):
            d = displays().get(int(m[1])); simctl("io", os.environ["SIM"], "screenshot", *([f"--display={d}"] if d else []), f"/tmp/earmark-shots/{m[2]}.png"); return self.out({})
        if p == "/api/me": return self.out(user())
        if p == "/api/libraries": return self.out({"libraries": [{"id": "l", "name": "Audiobooks", "mediaType": "book"}]})
        if p == "/api/libraries/l/items": return self.out({"results": [book(i, *b, False) for i, b in BOOKS.items()]})
        if m := re.fullmatch(r"/api/me/progress/(\w+)", p): return self.out(prog(m[1])) if m[1] in PROG else self.out({}, code=404)
        if m := re.fullmatch(r"/api/items/(\w+)/cover", p): return self.out(png(*COLORS[m[1]]), "image/png")
        if m := re.fullmatch(r"/api/items/(\w+)/file/(\w+)", p):
            print("AUDIO", m[1], m[2], flush=True); d = AUDIO[m[2]]; r = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range") or "")
            if not r: return self.out(d, "audio/wav", extra={"Accept-Ranges": "bytes"})
            a = int(r[1]); e = min(int(r[2]) if r[2] else len(d) - 1, len(d) - 1)
            return self.out(d[a:e + 1], "audio/wav", 206, {"Accept-Ranges": "bytes", "Content-Range": f"bytes {a}-{e}/{len(d)}"})
        if m := re.fullmatch(r"/api/items/(\w+)", p): return self.out(book(m[1], *BOOKS[m[1]], True))
        self.out({}, code=404)
ThreadingHTTPServer(("127.0.0.1", 13999), H).serve_forever()
