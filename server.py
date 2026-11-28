#!/usr/bin/env python3
"""Lokale label-app voor Argox-printers op Linux (via CUPS).

EXPERIMENTEEL: deze versie is geschreven naar het voorbeeld van de Windows-versie (server.ps1)
maar is nog niet getest op een echte Linux-machine met printer. Meld problemen via een issue.

- Alleen de Python-standaardbibliotheek (Python 3.8 of nieuwer), niets om te installeren.
- Luistert alleen op 127.0.0.1 (niet bereikbaar vanaf het netwerk).
- Gebruikt de CUPS-commando's lpstat, lp en cancel, en fc-list voor de lettertypen.
"""
import argparse
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

BASE = os.path.dirname(os.path.abspath(__file__))
INDEX = os.path.join(BASE, "web", "index.html")
MAX_BODY = 10 * 1024 * 1024
MAX_WIDTH_MM = 104
MAX_HEIGHT_PX = 8000          # = 1000 mm
PX_PER_MM = 8.0               # 203,2 dpi
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
BAD_PRINTER = re.compile(r"disabled|not accepting|offline|stopped|paused", re.I)

OPTIONS = None                # wordt gezet in main()
PRINT_LOCK = threading.Lock()


def run(cmd, timeout=15):
    """Voert een commando uit zonder shell. Geeft (returncode, stdout, stderr)."""
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout, p.stderr
    except FileNotFoundError:
        return 127, "", "%s niet gevonden (is CUPS geinstalleerd?)" % cmd[0]
    except subprocess.TimeoutExpired:
        return 124, "", "%s: time-out" % cmd[0]


def list_printers():
    rc, out, _ = run(["lpstat", "-a"])
    names = []
    if rc == 0:
        for line in out.splitlines():
            parts = line.split()
            if parts:
                names.append(parts[0])
    return names


def pick_default(printers):
    if OPTIONS.printer in printers:
        return OPTIONS.printer
    for p in printers:
        low = p.lower()
        if "argox" in low or "os-214" in low or "os214" in low:
            return p
    rc, out, _ = run(["lpstat", "-d"])
    m = re.search(r":\s*(\S+)\s*$", out.strip()) if rc == 0 else None
    if m and m.group(1) in printers:
        return m.group(1)
    return printers[0] if printers else ""


def list_fonts():
    rc, out, _ = run(["fc-list", ":", "family"])
    families = set()
    if rc == 0:
        for line in out.splitlines():
            for fam in line.split(","):
                fam = fam.strip().replace("\\-", "-")
                if fam:
                    families.add(fam)
    return sorted(families, key=str.lower)


def queue_status(printer):
    rc, out, err = run(["lpstat", "-p", printer])
    first = out.strip().splitlines()[0] if out.strip() else ""
    bad = bool(BAD_PRINTER.search(first)) if first else (rc != 0)
    printer_status = first if bad and first else ("Normal" if not bad else (err.strip() or "onbekend"))
    jobs = []
    _, out2, _ = run(["lpstat", "-o", printer])
    for line in out2.splitlines():
        m = re.match(r"^(\S+)-(\d+)\s", line)
        if m:
            jobs.append({"id": int(m.group(2)), "status": "Wachtend"})
    state = "error" if bad else ("printing" if jobs else "idle")
    return {"ok": True, "state": state, "printerStatus": printer_status, "jobs": jobs}


def print_png(data, copies, printer, dry):
    width_px, height_px = struct.unpack(">II", data[16:24])
    width_mm = round(width_px / PX_PER_MM, 1)
    height_mm = round(height_px / PX_PER_MM, 1)
    info = {"widthMm": width_mm, "heightMm": height_mm}
    if shutil.which("lp") is None:
        raise RuntimeError("Het commando 'lp' ontbreekt: installeer CUPS.")
    if dry:
        return info
    media = "Custom.%gx%gmm" % (width_mm, height_mm)
    fd, path = tempfile.mkstemp(suffix=".png")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        cmd = ["lp", "-d", printer, "-n", str(copies), "-o", "media=" + media,
               "-o", "fit-to-page", "-o", "ppi=203", path]
        rc, out, err = run(cmd, timeout=30)
    finally:
        try:
            os.unlink(path)
        except OSError:
            pass
    if rc != 0:
        raise RuntimeError("lp mislukt: " + (err.strip() or out.strip() or "onbekende fout"))
    return info


class Handler(BaseHTTPRequestHandler):
    server_version = "ArgoxLabel"

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (self.log_date_time_string(), fmt % args))

    # ---- hulpfuncties ----
    def _port(self):
        return self.server.server_address[1]

    def _send(self, status, content_type, body, extra=None):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _json(self, status, obj):
        self._send(status, "application/json; charset=utf-8", json.dumps(obj).encode("utf-8"))

    def _host_ok(self):
        host = (self.headers.get("Host") or "").lower()
        port = self._port()
        return host in ("127.0.0.1:%d" % port, "localhost:%d" % port)

    def _guard(self):
        """Alleen de eigen pagina mag de API aanroepen (tegen misbruik door andere websites)."""
        if not self._host_ok():
            self._json(403, {"ok": False, "message": "Verzoek geweigerd (host)."})
            return False
        if self.headers.get("X-Label-App") != "1":
            self._json(403, {"ok": False, "message": "Verzoek geweigerd."})
            return False
        origin = self.headers.get("Origin")
        port = self._port()
        if origin and origin not in ("http://127.0.0.1:%d" % port, "http://localhost:%d" % port):
            self._json(403, {"ok": False, "message": "Verzoek geweigerd (origin)."})
            return False
        return True

    def _printer_param(self, query):
        printer = (query.get("printer") or [""])[0]
        if printer not in list_printers():
            self._json(400, {"ok": False, "message": "Onbekende printer: %s" % printer})
            return None
        return printer

    # ---- routes ----
    def do_GET(self):
        url = urlparse(self.path)
        path, query = url.path, parse_qs(url.query)
        if not self._host_ok():
            self._json(403, {"ok": False, "message": "Verzoek geweigerd (host)."})
            return
        if path in ("/", "/index.html"):
            with open(INDEX, "rb") as f:
                html = f.read()
            csp = ("default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
                   "img-src 'self' data: blob:; connect-src 'self'")
            self._send(200, "text/html; charset=utf-8", html, {"Content-Security-Policy": csp})
        elif path == "/favicon.ico":
            self._send(204, "image/x-icon", b"")
        elif path == "/api/config":
            printers = list_printers()
            self._json(200, {"printers": printers, "defaultPrinter": pick_default(printers),
                             "fonts": list_fonts(), "maxWidthMm": MAX_WIDTH_MM,
                             "maxHeightMm": MAX_HEIGHT_PX / PX_PER_MM})
        elif path == "/api/status":
            if not self._guard():
                return
            printer = self._printer_param(query)
            if printer:
                self._json(200, queue_status(printer))
        else:
            self._json(404, {"ok": False, "message": "Niet gevonden."})

    def do_POST(self):
        url = urlparse(self.path)
        path, query = url.path, parse_qs(url.query)
        if path == "/api/print":
            self._handle_print(query)
        elif path == "/api/clear-queue":
            self._handle_clear(query)
        else:
            self._json(404, {"ok": False, "message": "Niet gevonden."})

    def _handle_clear(self, query):
        if not self._guard():
            return
        printer = self._printer_param(query)
        if not printer:
            return
        before = len(queue_status(printer)["jobs"])
        rc, _, err = run(["cancel", "-a", printer])
        if rc != 0:
            self._json(500, {"ok": False, "message": "Leegmaken mislukt: " + err.strip()})
            return
        self._json(200, {"ok": True, "removed": before})

    def _handle_print(self, query):
        if not self._guard():
            return
        if self.headers.get("Content-Type") != "image/png":
            self._json(400, {"ok": False, "message": "Verwacht een PNG-afbeelding."})
            return
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length <= 0 or length > MAX_BODY:
            self._json(413, {"ok": False, "message": "Afbeelding ontbreekt of is te groot."})
            return
        try:
            width_mm = float((query.get("widthMm") or [""])[0])
            copies = int((query.get("copies") or [""])[0])
        except ValueError:
            self._json(400, {"ok": False, "message": "Ongeldige waarden voor breedte of aantal."})
            return
        dry = (query.get("dry") or [""])[0] == "1"
        if not 10 <= width_mm <= MAX_WIDTH_MM:
            self._json(400, {"ok": False, "message": "Rolbreedte moet tussen 10 en %d mm liggen." % MAX_WIDTH_MM})
            return
        if not 1 <= copies <= 20:
            self._json(400, {"ok": False, "message": "Aantal kopieen moet tussen 1 en 20 liggen."})
            return
        printer = self._printer_param(query)
        if not printer:
            return
        data = self.rfile.read(length)
        if len(data) < 24 or data[:8] != PNG_MAGIC or data[12:16] != b"IHDR":
            self._json(400, {"ok": False, "message": "Geen geldige PNG."})
            return
        w_px, h_px = struct.unpack(">II", data[16:24])
        if not (80 <= w_px <= MAX_WIDTH_MM * 8 + 2 and 16 <= h_px <= MAX_HEIGHT_PX):
            self._json(400, {"ok": False, "message": "Afmetingen niet toegestaan (%d x %d punten)." % (w_px, h_px)})
            return
        if abs(w_px - width_mm * PX_PER_MM) > 2:
            self._json(400, {"ok": False, "message": "Breedte van de afbeelding komt niet overeen met de rolbreedte."})
            return
        try:
            with PRINT_LOCK:
                info = print_png(data, copies, printer, dry)
        except Exception as exc:  # noqa: BLE001 - melding naar de gebruiker
            self._json(500, {"ok": False, "message": str(exc)})
            return
        msg = ("Controle gelukt, er is niets afgedrukt." if dry
               else "Verstuurd naar %s (%d x)." % (printer, copies))
        self._json(200, {"ok": True, "dry": dry, "message": msg, "info": info})


def main():
    global OPTIONS
    parser = argparse.ArgumentParser(description="Lokale label-app voor Argox-printers (Linux/CUPS).")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--printer", default="Argox_OS-214", help="Naam van de CUPS-printer (standaard: automatisch zoeken)")
    parser.add_argument("--open", action="store_true", help="Open de pagina in de browser")
    OPTIONS = parser.parse_args()

    try:
        server = ThreadingHTTPServer(("127.0.0.1", OPTIONS.port), Handler)
    except OSError as exc:
        print("Kan niet starten op poort %d (al in gebruik?): %s" % (OPTIONS.port, exc))
        return 1
    url = "http://127.0.0.1:%d/" % OPTIONS.port
    print("Label-app draait op %s  (stoppen: Ctrl+C)" % url)
    if OPTIONS.open:
        threading.Timer(0.5, lambda: webbrowser.open(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
