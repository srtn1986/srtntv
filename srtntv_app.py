#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# ============================================================
#  SRTN TV - macOS Xtream Codes Oynatici (yeni arayuz)
#  Python 3 + pywebview (HTML/CSS arayuz) + VLC
#  Eski Tkinter surumu: srtntv_mac.py
# ============================================================
import os, sys, json, time, threading, subprocess, datetime, urllib.request, urllib.parse

import webview

APP_NAME = "SRTN TV"
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
# Ayarlar kullanicinin Library klasorunde durur (uygulama paketi ve harici disk degisse de kalir)
SUPPORT_DIR = os.path.expanduser("~/Library/Application Support/SRTN TV")
CONFIG_PATH = os.path.join(SUPPORT_DIR, "config.json")
LEGACY_CONFIG = os.path.join(SCRIPT_DIR, "config.json")
# PyInstaller ile paketlenince ui/ klasoru sys._MEIPASS altinda olur
RES_DIR = getattr(sys, "_MEIPASS", SCRIPT_DIR)
UI_INDEX = os.path.join(RES_DIR, "ui", "index.html")
UA = "okhttp/4.9.3"
DEFAULT_SERVER = "http://nexa4k.space:8080"
RECENT_MAX = 16

_cfg_lock = threading.Lock()


# ---------------- Ayar ----------------
def load_config():
    cfg = {"server": DEFAULT_SERVER, "username": "", "password": "", "format": "ts",
           "remember": True, "installed_version": 0}
    # eski surumun yanindaki config.json'u (varsa) bir kez tasi
    path = CONFIG_PATH if os.path.exists(CONFIG_PATH) else (LEGACY_CONFIG if os.path.exists(LEGACY_CONFIG) else None)
    if path:
        try:
            with open(path, "r", encoding="utf-8") as f:
                cfg.update(json.load(f))
        except Exception:
            pass
    cfg.setdefault("favorites", {"live": [], "vod": [], "series": []})
    cfg.setdefault("recent", [])
    return cfg


def save_config(cfg):
    with _cfg_lock:
        try:
            os.makedirs(SUPPORT_DIR, exist_ok=True)
            tmp = CONFIG_PATH + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(cfg, f, indent=2, ensure_ascii=False)
            os.replace(tmp, CONFIG_PATH)
        except Exception:
            pass


# ---------------- HTTP ----------------
def http_get(url, timeout=30):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read().decode("utf-8", "replace")


def normalize_server(s):
    s = (s or "").strip()
    if s and not s.startswith(("http://", "https://")):
        s = "http://" + s
    return s.rstrip("/")


# ---------------- VLC ----------------
def find_vlc():
    for p in ("/Applications/VLC.app", os.path.expanduser("~/Applications/VLC.app")):
        if os.path.exists(p):
            return p
    return None


def _s(v):
    return "" if v is None else str(v)


# ============================================================
#  JS'e acilan API (window.pywebview.api.*)
# ============================================================
class Api:
    def __init__(self):
        self.cfg = load_config()
        self.base = self.user = self.pw = ""
        self.data = {"live": None, "vod": None, "series": None}
        self.raw = {"live": {}, "vod": {}, "series": {}}   # id -> kucuk kayit (oynatma/son izlenen icin)
        self.window = None

    # ---- yardimcilar ----
    def _api(self, action=None, extra=""):
        url = (self.base + "/player_api.php?username=" + urllib.parse.quote(self.user)
               + "&password=" + urllib.parse.quote(self.pw))
        if action:
            url += "&action=" + action
        if extra:
            url += extra
        txt = http_get(url)
        return json.loads(txt) if txt.strip() else None

    def _fetch(self, action):
        try:
            r = self._api(action)
            return r if isinstance(r, list) else []
        except Exception:
            return []

    # ---- baslangic ----
    def get_state(self):
        c = self.cfg
        return {
            "server": c.get("server") or DEFAULT_SERVER,
            "username": c.get("username", ""),
            "password": c.get("password", ""),
            "remember": bool(c.get("remember", True)),
            "format": c.get("format", "ts"),
            "vlc": bool(find_vlc()),
            "favorites": c.get("favorites"),
            "recent": c.get("recent", []),
        }

    def connect(self, server, username, password, remember):
        self.base = normalize_server(server)
        self.user = (username or "").strip()
        self.pw = password or ""
        if not self.base or not self.user:
            return {"ok": False, "error": "Sunucu ve kullanıcı adı gerekli."}
        try:
            info = self._api()
        except Exception as e:
            return {"ok": False, "error": "Sunucuya ulaşılamadı: %s" % e}
        if not info or not isinstance(info, dict) or not info.get("user_info"):
            return {"ok": False, "error": "Sunucudan geçerli yanıt alınamadı. Sunucu ve port doğru mu?"}
        ui = info["user_info"]
        if _s(ui.get("auth")) != "1":
            return {"ok": False, "error": "Giriş başarısız: kullanıcı adı ya da şifre hatalı, veya hesap pasif."}

        exp = ui.get("exp_date")
        try:
            exptxt = datetime.datetime.fromtimestamp(int(exp)).strftime("%d.%m.%Y") if exp and _s(exp) != "null" else "Sınırsız"
        except Exception:
            exptxt = "?"

        c = self.cfg
        c["server"] = server
        c["remember"] = bool(remember)
        c["username"] = self.user if remember else ""
        c["password"] = self.pw if remember else ""
        save_config(c)
        self.data = {"live": None, "vod": None, "series": None}
        return {"ok": True, "account": {
            "status": _s(ui.get("status")) or "Active",
            "exp": exptxt,
            "active": _s(ui.get("active_cons")),
            "max": _s(ui.get("max_connections")),
        }}

    # ---- veri ----
    def load(self, mode):
        """Bir modun kategorilerini ve ogelerini kompakt bicimde dondurur."""
        if self.data.get(mode) is not None:
            return self.data[mode]
        if mode == "live":
            cats, items = self._fetch("get_live_categories"), self._fetch("get_live_streams")
            out = [[_s(it.get("stream_id")), _s(it.get("name")), _s(it.get("stream_icon")), _s(it.get("category_id"))]
                   for it in items]
        elif mode == "vod":
            cats, items = self._fetch("get_vod_categories"), self._fetch("get_vod_streams")
            out = [[_s(it.get("stream_id")), _s(it.get("name")), _s(it.get("stream_icon")), _s(it.get("category_id")),
                    _s(it.get("rating")), int(it.get("added") or 0) if _s(it.get("added")).isdigit() else 0,
                    _s(it.get("container_extension")) or "mp4"]
                   for it in items]
        elif mode == "series":
            cats, items = self._fetch("get_series_categories"), self._fetch("get_series")
            out = []
            for it in items:
                lm = _s(it.get("last_modified"))
                out.append([_s(it.get("series_id")), _s(it.get("name")), _s(it.get("cover")), _s(it.get("category_id")),
                            _s(it.get("rating")), int(lm) if lm.isdigit() else 0, _s(it.get("releaseDate") or it.get("release_date"))[:4]])
        else:
            return {"cats": [], "items": []}
        catlist = [[_s(c.get("category_id")), _s(c.get("category_name"))] for c in cats]
        self.raw[mode] = {row[0]: row for row in out}
        res = {"cats": catlist, "items": out}
        self.data[mode] = res
        return res

    def series_info(self, series_id):
        try:
            info = self._api("get_series_info", "&series_id=" + urllib.parse.quote(_s(series_id))) or {}
        except Exception as e:
            return {"ok": False, "error": str(e)}
        meta = info.get("info") or {}
        seasons = []
        episodes = info.get("episodes") or {}
        if isinstance(episodes, dict):
            def skey(k):
                return int(k) if _s(k).isdigit() else 9999
            for season in sorted(episodes, key=skey):
                eps = []
                for ep in episodes[season] or []:
                    epi = ep.get("info") or {}
                    if not isinstance(epi, dict):
                        epi = {}
                    eps.append({
                        "id": _s(ep.get("id")),
                        "num": _s(ep.get("episode_num")),
                        "title": _s(ep.get("title")),
                        "ext": _s(ep.get("container_extension")) or "mp4",
                        "img": _s(epi.get("movie_image") or epi.get("cover_big")),
                        "dur": _s(epi.get("duration")),
                        "plot": _s(epi.get("plot")),
                    })
                seasons.append({"season": _s(season), "episodes": eps})
        return {"ok": True, "info": {
            "name": _s(meta.get("name")), "plot": _s(meta.get("plot")), "genre": _s(meta.get("genre")),
            "cast": _s(meta.get("cast")), "rating": _s(meta.get("rating")),
            "year": _s(meta.get("releaseDate") or meta.get("release_date"))[:4],
            "cover": _s(meta.get("cover")),
            "backdrop": _s((meta.get("backdrop_path") or [""])[0] if isinstance(meta.get("backdrop_path"), list) else meta.get("backdrop_path")),
        }, "seasons": seasons}

    def vod_info(self, vod_id):
        try:
            info = self._api("get_vod_info", "&vod_id=" + urllib.parse.quote(_s(vod_id))) or {}
        except Exception as e:
            return {"ok": False, "error": str(e)}
        i = info.get("info") or {}
        if not isinstance(i, dict):
            i = {}
        bd = i.get("backdrop_path")
        return {"ok": True, "info": {
            "plot": _s(i.get("plot") or i.get("description")), "genre": _s(i.get("genre")),
            "cast": _s(i.get("cast") or i.get("actors")), "director": _s(i.get("director")),
            "rating": _s(i.get("rating")), "duration": _s(i.get("duration")),
            "year": _s(i.get("releasedate") or i.get("release_date"))[:4],
            "backdrop": _s(bd[0] if isinstance(bd, list) and bd else bd),
        }}

    def short_epg(self, stream_id):
        """Canli kanalda simdi ne var (varsa)."""
        try:
            r = self._api("get_short_epg", "&stream_id=%s&limit=2" % urllib.parse.quote(_s(stream_id))) or {}
        except Exception:
            return []
        out = []
        import base64
        for e in (r.get("epg_listings") or [])[:2]:
            def dec(v):
                try:
                    return base64.b64decode(v).decode("utf-8", "replace")
                except Exception:
                    return _s(v)
            out.append({"title": dec(e.get("title")), "start": _s(e.get("start_timestamp")), "end": _s(e.get("stop_timestamp"))})
        return out

    # ---- oynatma ----
    def _open_vlc(self, url):
        if not find_vlc():
            return {"ok": False, "error": "VLC bulunamadı. https://www.videolan.org adresinden kurun."}
        try:
            subprocess.Popen(["open", "-a", "VLC", url])
            return {"ok": True}
        except Exception as e:
            return {"ok": False, "error": str(e)}

    def play(self, mode, item_id, fmt=None):
        u, p = urllib.parse.quote(self.user), urllib.parse.quote(self.pw)
        item_id = _s(item_id)
        row = self.raw.get(mode, {}).get(item_id)
        if mode == "live":
            fmt = fmt or self.cfg.get("format", "ts")
            url = "%s/live/%s/%s/%s.%s" % (self.base, u, p, item_id, fmt)
        elif mode == "vod":
            ext = (row[6] if row and len(row) > 6 else "") or "mp4"
            url = "%s/movie/%s/%s/%s.%s" % (self.base, u, p, item_id, ext)
        else:
            return {"ok": False, "error": "Bilinmeyen tür"}
        res = self._open_vlc(url)
        if res.get("ok") and row:
            self._add_recent({"mode": mode, "id": item_id, "name": row[1], "icon": row[2], "t": int(time.time())})
        return res

    def play_episode(self, ep_id, ext, series_id, label):
        u, p = urllib.parse.quote(self.user), urllib.parse.quote(self.pw)
        url = "%s/series/%s/%s/%s.%s" % (self.base, u, p, _s(ep_id), _s(ext) or "mp4")
        res = self._open_vlc(url)
        if res.get("ok"):
            row = self.raw.get("series", {}).get(_s(series_id))
            self._add_recent({"mode": "series", "id": _s(series_id), "name": (row[1] if row else "") ,
                              "icon": (row[2] if row else ""), "sub": _s(label), "t": int(time.time())})
        return res

    # ---- favori / son izlenen ----
    def _add_recent(self, entry):
        rec = [r for r in self.cfg.get("recent", []) if not (r.get("mode") == entry["mode"] and r.get("id") == entry["id"])]
        rec.insert(0, entry)
        self.cfg["recent"] = rec[:RECENT_MAX]
        save_config(self.cfg)

    def get_recent(self):
        return self.cfg.get("recent", [])

    def toggle_favorite(self, mode, item_id):
        favs = self.cfg.setdefault("favorites", {"live": [], "vod": [], "series": []})
        lst = favs.setdefault(mode, [])
        item_id = _s(item_id)
        if item_id in lst:
            lst.remove(item_id); on = False
        else:
            lst.insert(0, item_id); on = True
        save_config(self.cfg)
        return {"on": on, "favorites": favs}

    def set_format(self, fmt):
        if fmt in ("ts", "m3u8"):
            self.cfg["format"] = fmt
            save_config(self.cfg)
        return fmt

    def logout(self):
        self.cfg["password"] = ""
        save_config(self.cfg)
        self.data = {"live": None, "vod": None, "series": None}
        return True


# ============================================================
#  macOS pencere ayarlari: saydam baslik cubugu, trafik isiklari icerigin ustunde
# ============================================================
def style_native_window(window):
    try:
        import AppKit
        from PyObjCTools import AppHelper

        def apply():
            w = window.native
            if w is None:
                return
            for b in (AppKit.NSWindowCloseButton, AppKit.NSWindowMiniaturizeButton, AppKit.NSWindowZoomButton):
                btn = w.standardWindowButton_(b)
                if btn is not None:
                    btn.setHidden_(False)
            w.setTitlebarAppearsTransparent_(True)
            w.setTitleVisibility_(AppKit.NSWindowTitleHidden)
            w.setStyleMask_(w.styleMask() | AppKit.NSWindowStyleMaskResizable | AppKit.NSWindowStyleMaskFullSizeContentView)
            w.setMovableByWindowBackground_(False)
        AppHelper.callAfter(apply)
    except Exception:
        pass


def main():
    api = Api()
    window = webview.create_window(
        APP_NAME, url=UI_INDEX, js_api=api,
        width=1280, height=820, min_size=(980, 640),
        background_color="#0a0b10", frameless=True, easy_drag=False,
        text_select=False,
    )
    api.window = window
    window.events.shown += lambda: style_native_window(window)
    webview.start(debug=bool(os.environ.get("SRTNTV_DEBUG")))


if __name__ == "__main__":
    main()
