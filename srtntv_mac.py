#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# ============================================================
#  SRTN TV - macOS Xtream Codes Oynatici
#  Python 3 + Tkinter + VLC
# ============================================================
import os, sys, json, threading, subprocess, datetime, queue, hashlib, base64, tempfile
import urllib.request, urllib.parse, urllib.error
import tkinter as tk
from tkinter import ttk, messagebox

APP_NAME = "SRTN TV"
SCRIPT_VERSION = 4   # update_mac.json "version" ile ayni tutun
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
CONFIG_PATH = os.path.join(SCRIPT_DIR, "config.json")
UPDATE_URL_FILE = os.path.join(SCRIPT_DIR, "update_url.txt")
UA = "okhttp/4.9.3"

# ---------------- Tema ----------------
BG0 = "#12141b"; BG1 = "#1a1d26"; BG2 = "#161820"
ROWA = "#1c1f29"; ACCENT = "#3b82f6"; ACCENTDIM = "#253d6e"
TXT = "#ecedf4"; SUB = "#969dad"; INPUT = "#222632"; OKC = "#4ac97e"
LINE = "#262a36"; HOVER = "#2c3242"; GOLD = "#f5c451"
FONT = "Helvetica Neue"
CACHE_DIR = os.path.expanduser("~/Library/Caches/SRTN TV/img")
LIST_IMG = (60, 40)      # liste logosu kutusu (genislik, yukseklik)
DETAIL_IMG = (280, 250)  # detay paneli gorsel alani

# ---------------- Ayar ----------------
def load_config():
    if os.path.exists(CONFIG_PATH):
        try:
            with open(CONFIG_PATH, "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            pass
    return {"server": "http://nexa4k.space:8080", "username": "", "password": "",
            "format": "ts", "remember": True, "installed_version": 0}

def save_config(cfg):
    try:
        with open(CONFIG_PATH, "w", encoding="utf-8") as f:
            json.dump(cfg, f, indent=2)
    except Exception:
        pass

cfg = load_config()

# ---------------- HTTP ----------------
class LoginError(Exception):
    pass

def http_get(url, timeout=25):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        # Xtream panelleri hatali giriste 401/403/512 doner
        if e.code in (401, 403, 512):
            raise LoginError("Giriş başarısız (kullanıcı adı/şifre hatalı veya hesap pasif).")
        raise Exception("Sunucu hatası: HTTP %s" % e.code)
    except urllib.error.URLError as e:
        raise Exception("Sunucuya ulaşılamadı: %s" % getattr(e, "reason", e))

def api_get(base, user, pw, action=None, extra=""):
    url = base + "/player_api.php?username=" + urllib.parse.quote(user) + "&password=" + urllib.parse.quote(pw)
    if action:
        url += "&action=" + action
    if extra:
        url += extra
    txt = http_get(url)
    if not txt.strip():
        return None
    return json.loads(txt)

# ---------------- Otomatik guncelleme ----------------
def read_update_url():
    if os.path.exists(UPDATE_URL_FILE):
        try:
            with open(UPDATE_URL_FILE, "r", encoding="utf-8") as f:
                u = f.read().strip()
                if u:
                    return u
        except Exception:
            pass
    return ""

REMOTE_SERVER = None

def check_update():
    global REMOTE_SERVER
    up = read_update_url()
    if not up or not up.startswith("http"):
        return
    try:
        meta = json.loads(http_get(up, timeout=6))
        if meta.get("server"):
            REMOTE_SERVER = str(meta["server"])
            if cfg.get("server") != REMOTE_SERVER:
                cfg["server"] = REMOTE_SERVER
                save_config(cfg)
        remote_v = int(meta.get("version", 0))
        local_v = max(int(cfg.get("installed_version", 0) or 0), SCRIPT_VERSION)
        if remote_v > local_v and meta.get("script_url"):
            new = http_get(str(meta["script_url"]), timeout=25)
            if new and len(new) > 2000 and "SRTN TV" in new:
                compile(new, "srtntv_mac.py", "exec")   # bozuk dosyayi yazma
                tmp = os.path.abspath(__file__) + ".new"
                with open(tmp, "w", encoding="utf-8") as f:
                    f.write(new)
                os.replace(tmp, os.path.abspath(__file__))
                cfg["installed_version"] = remote_v
                if REMOTE_SERVER:
                    cfg["server"] = REMOTE_SERVER
                save_config(cfg)
                # yeniden baslat
                os.execv(sys.executable, [sys.executable, os.path.abspath(__file__)])
    except Exception:
        pass

# ---------------- VLC ----------------
def find_vlc():
    for p in ("/Applications/VLC.app", os.path.expanduser("~/Applications/VLC.app")):
        if os.path.exists(p):
            return p
    return None

def play_url(url):
    if not find_vlc():
        messagebox.showwarning("VLC yok", "Oynatma için VLC gerekli.\nhttps://www.videolan.org/ adresinden kurun.")
        return
    try:
        subprocess.Popen(["open", "-a", "VLC", url])
        set_status("VLC'de oynatılıyor…")
    except Exception as e:
        messagebox.showerror("Hata", str(e))

# ---------------- macOS uyumlu duz dugme ----------------
class FlatButton(tk.Label):
    """macOS'ta tk.Button arka plan rengini yok sayar; Label ile taklit."""
    def __init__(self, parent, text, command, bg, fg, hover, font=(FONT, 12)):
        super().__init__(parent, text=text, bg=bg, fg=fg, font=font, cursor="pointinghand")
        self._cmd = command; self._bg = bg; self._hover = hover; self._enabled = True
        self.bind("<Button-1>", self._click)
        self.bind("<Enter>", lambda e: self._enabled and tk.Label.config(self, bg=self._hover))
        self.bind("<Leave>", lambda e: tk.Label.config(self, bg=self._bg))

    def _click(self, e):
        if self._enabled and self._cmd:
            self._cmd()

    def config(self, **kw):
        if "state" in kw:
            self._enabled = kw.pop("state") != "disabled"
            kw.setdefault("fg", "white" if self._enabled else "#9aa6c0")
        if "bg" in kw:
            self._bg = kw["bg"]
        if "hover" in kw:
            self._hover = kw.pop("hover")
        return tk.Label.config(self, **kw)
    configure = config

# ---------------- Gorsel (logo/afis) yukleyici ----------------
def fetch_image_file(url, fit):
    """Gorseli indirir, macOS 'sips' ile PNG'ye cevirip 'fit' (g, y) kutusuna sigdirir."""
    os.makedirs(CACHE_DIR, exist_ok=True)
    key = hashlib.md5(("%s|%dx%d" % (url, fit[0], fit[1])).encode("utf-8")).hexdigest()
    out = os.path.join(CACHE_DIR, key + ".png")
    if os.path.exists(out):
        return out
    bad = out + ".bad"
    if os.path.exists(bad):
        return None
    safe = urllib.parse.quote(url, safe=":/?&=%#@+,;~!$'()*")
    req = urllib.request.Request(safe, headers={"User-Agent": "Mozilla/5.0"})
    fd, tmp = tempfile.mkstemp(dir=CACHE_DIR)
    try:
        with urllib.request.urlopen(req, timeout=10) as r, os.fdopen(fd, "wb") as f:
            f.write(r.read(8 * 1024 * 1024))
        info = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", tmp],
                              capture_output=True, text=True, timeout=20).stdout
        dims = {k.strip(): v.strip() for k, v in (l.split(":", 1) for l in info.splitlines() if ":" in l)}
        w = int(dims.get("pixelWidth") or 0)
        h = int(dims.get("pixelHeight") or 0)
        if w <= 0 or h <= 0:
            open(bad, "w").close()
            return None
        sc = min(fit[0] / w, fit[1] / h, 1.5)
        nw, nh = max(1, int(w * sc)), max(1, int(h * sc))
        res = subprocess.run(["sips", "-s", "format", "png", "-z", str(nh), str(nw), tmp, "--out", out + ".tmp"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20)
        if res.returncode == 0 and os.path.exists(out + ".tmp"):
            os.replace(out + ".tmp", out)
            return out
        open(bad, "w").close()
        return None
    except urllib.error.HTTPError:
        open(bad, "w").close()   # 404 vb: tekrar deneme
        return None
    except Exception:
        return None
    finally:
        for f in (tmp, out + ".tmp"):
            try: os.remove(f)
            except OSError: pass


class ImageLoader:
    """Arka planda gorsel yukler; en son istenen once (ekrandaki satirlar)."""
    def __init__(self, app, workers=6):
        self.app = app
        self.cache = {}          # (url, fit, framed) -> PhotoImage | None
        self.pending = set()
        self.q = queue.LifoQueue()
        for _ in range(workers):
            threading.Thread(target=self._work, daemon=True).start()

    def get(self, url, fit, framed=False, on_ready=None):
        """Hazirsa PhotoImage dondurur; degilse yuklemeyi baslatir ve None dondurur."""
        if not url or not str(url).startswith("http"):
            return None
        key = (url, fit, framed)
        if key in self.cache:
            return self.cache[key]
        if key not in self.pending:
            self.pending.add(key)
            self.q.put((key, on_ready))
        return None

    def _work(self):
        while True:
            key, cb = self.q.get()
            path = fetch_image_file(key[0], key[1])
            self.app.ui(lambda k=key, p=path, c=cb: self._ready(k, p, c))

    def _ready(self, key, path, cb):
        self.pending.discard(key)
        img = None
        if path:
            try:
                img = tk.PhotoImage(file=path)
                if key[2]:   # sabit kutuya ortala -> liste hizali kalsin
                    w, h = key[1]
                    framed = tk.PhotoImage(width=w, height=h)
                    framed.tk.call(framed, "copy", img, "-to",
                                   max(0, (w - img.width()) // 2), max(0, (h - img.height()) // 2))
                    img = framed
            except Exception:
                img = None
        self.cache[key] = img
        if cb:
            cb()

    def trim(self, limit=3000):
        if len(self.cache) > limit:
            self.cache = {k: v for k, v in self.cache.items() if not k[2]}


def b64(s):
    try:
        return base64.b64decode(s).decode("utf-8", "replace").strip()
    except Exception:
        return str(s or "").strip()

def fnum(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return 0.0

# ============================================================
#  UYGULAMA
# ============================================================
MODES = {"live": "Canlı TV", "vod": "Filmler", "series": "Diziler"}
SEARCH_HINT = "Ara…  (⌘F)"

class App:
    def __init__(self, root):
        self.root = root
        self.base = ""; self.user = ""; self.pw = ""
        self.live_cats = {}; self.vod_cats = {}; self.ser_cats = {}
        self.live_all = []; self.vod_all = []; self.ser_all = []
        self.mode = "live"
        self.filtered = []
        self.cur_cat = "all"
        self._uiq = queue.Queue()   # is parcaciklarindan arayuze guvenli gecis
        self._search_job = None; self._detail_job = None; self._detail_token = 0
        self.images = ImageLoader(self)
        self.build_ui()
        self._poll_ui()

    def ui(self, fn):
        """Arka plan is parcacigindan arayuz islemi istemek icin."""
        self._uiq.put(fn)

    def _poll_ui(self):
        try:
            while True:
                self._uiq.get_nowait()()
        except queue.Empty:
            pass
        self.root.after(40, self._poll_ui)

    # ---------------------------------------------------------- stil
    def _styles(self):
        st = ttk.Style(self.root)
        st.theme_use("clam")
        for name, rh, size in (("Chan.Treeview", 50, 13), ("Cat.Treeview", 34, 12)):
            st.configure(name, background=BG2, fieldbackground=BG2, foreground=TXT, borderwidth=0,
                         relief="flat", rowheight=rh, font=(FONT, size))
            st.map(name, background=[("selected", ACCENTDIM)], foreground=[("selected", "white")])
            st.layout(name, [("Treeview.treearea", {"sticky": "nswe"})])
        st.layout("Dark.Vertical.TScrollbar",   # oksuz, ince kaydirma cubugu
                  [("Vertical.Scrollbar.trough", {"sticky": "ns", "children":
                    [("Vertical.Scrollbar.thumb", {"expand": "1", "sticky": "nswe"})]})])
        st.configure("Dark.Vertical.TScrollbar", troughcolor=BG2, background="#2a2f3d", bordercolor=BG2,
                     lightcolor="#2a2f3d", darkcolor="#2a2f3d", gripcount=0, arrowsize=9, relief="flat")
        st.map("Dark.Vertical.TScrollbar", background=[("active", HOVER)])
        st.configure("TCombobox", fieldbackground=INPUT, background=INPUT, foreground=TXT,
                     arrowcolor=SUB, bordercolor=LINE, lightcolor=INPUT, darkcolor=INPUT,
                     selectbackground=INPUT, selectforeground=TXT, padding=4)
        st.map("TCombobox", fieldbackground=[("readonly", INPUT)], foreground=[("readonly", TXT)])
        self.root.option_add("*TCombobox*Listbox.background", INPUT)
        self.root.option_add("*TCombobox*Listbox.foreground", TXT)
        self.root.option_add("*TCombobox*Listbox.selectBackground", ACCENT)

    def _placeholder(self):
        w, h = LIST_IMG
        img = tk.PhotoImage(width=w, height=h)
        img.put(INPUT, to=(10, 2, w - 10, h - 2))
        img.put("#2a2f3d", to=(w // 2 - 7, h // 2 - 5, w // 2 + 7, h // 2 + 5))
        return img

    # ---------------------------------------------------------- arayuz
    def build_ui(self):
        r = self.root
        r.title(APP_NAME)
        r.configure(bg=BG0)
        r.geometry("1280x800")
        r.minsize(1060, 640)
        self._styles()
        self.ph = self._placeholder()

        # ---- Ust bar: logo + giris ----
        head = tk.Frame(r, bg=BG1, height=92); head.pack(fill="x"); head.pack_propagate(False)
        try:
            ico = tk.PhotoImage(file=os.path.join(SCRIPT_DIR, "icon.png")).subsample(5)
            self._head_icon = ico
            tk.Label(head, image=ico, bg=BG1).place(x=14, y=20)
        except Exception:
            pass
        brand = tk.Frame(head, bg=BG1)
        brand.place(x=70, rely=0.5, anchor="w")
        tk.Label(brand, text="SRTN TV", bg=BG1, fg=TXT, font=(FONT, 21, "bold"), bd=0, pady=0).pack(anchor="w")
        tk.Label(brand, text="IPTV Oynatıcı", bg=BG1, fg=SUB, font=(FONT, 11), bd=0, pady=0).pack(anchor="w", padx=2, pady=(2, 0))

        def lbl(t, x):
            tk.Label(head, text=t, bg=BG1, fg=SUB, font=(FONT, 10, "bold")).place(x=x, y=12)
        X = 240
        lbl("SUNUCU", X)
        self.e_server = self._entry(head); self.e_server.place(x=X, y=32, width=250, height=30)
        lbl("KULLANICI ADI", X + 262)
        self.e_user = self._entry(head); self.e_user.place(x=X + 262, y=32, width=150, height=30)
        lbl("ŞİFRE", X + 424)
        self.e_pass = self._entry(head, show="•"); self.e_pass.place(x=X + 424, y=32, width=150, height=30)

        self.show_var = tk.IntVar()
        self._check(head, "Göster", self.show_var, self._toggle_pw).place(x=X + 424, y=65)
        self.remember_var = tk.IntVar(value=1 if cfg.get("remember", True) else 0)
        self._check(head, "Hatırla", self.remember_var).place(x=X + 504, y=65)

        self.b_connect = FlatButton(head, "BAĞLAN", self.connect, ACCENT, "white", "#4f96ff",
                                    font=(FONT, 13, "bold"))
        self.b_connect.place(x=X + 592, y=29, width=156, height=36)

        self.acct = tk.Frame(head, bg=BG1)
        self.acct.place(relx=1.0, x=-16, y=18, anchor="ne")
        self.lbl_state = tk.Label(self.acct, text="", bg=BG1, fg=OKC, font=(FONT, 12, "bold"), anchor="e")
        self.lbl_state.pack(anchor="e")
        self.lbl_acct = tk.Label(self.acct, text="", bg=BG1, fg=SUB, font=(FONT, 11), justify="right", anchor="e")
        self.lbl_acct.pack(anchor="e")

        # ---- Mod seridi: sekmeler + arama + format ----
        bar = tk.Frame(r, bg=BG0, height=58); bar.pack(fill="x"); bar.pack_propagate(False)
        self.mode_btns = {}
        for i, (m, t) in enumerate(MODES.items()):
            b = FlatButton(bar, t, lambda m=m: self.set_mode(m), INPUT, SUB, HOVER, font=(FONT, 13, "bold"))
            b.place(x=16 + i * 132, y=12, width=124, height=34)
            self.mode_btns[m] = b

        self.cmb_fmt = None
        right = tk.Frame(bar, bg=BG0); right.pack(side="right", padx=16)
        tk.Label(right, text="FORMAT", bg=BG0, fg=SUB, font=(FONT, 10, "bold")).pack(side="left", padx=(0, 6))
        self.fmt_var = tk.StringVar(value=cfg.get("format", "ts"))
        self.cmb_fmt = ttk.Combobox(right, textvariable=self.fmt_var, values=["ts", "m3u8"],
                                    state="readonly", width=6, font=(FONT, 12))
        self.cmb_fmt.pack(side="left")
        self.cmb_fmt.bind("<<ComboboxSelected>>", lambda e: (cfg.__setitem__("format", self.fmt_var.get()), save_config(cfg)))

        sbox = tk.Frame(bar, bg=INPUT, highlightthickness=1, highlightbackground=LINE)
        sbox.place(x=430, y=12, height=34, relwidth=1.0, width=-430 - 190)
        tk.Label(sbox, text="⌕", bg=INPUT, fg=SUB, font=(FONT, 16)).pack(side="left", padx=(10, 4))
        self.search_var = tk.StringVar()
        self.e_search = tk.Entry(sbox, textvariable=self.search_var, bg=INPUT, fg=SUB, insertbackground=TXT,
                                 bd=0, highlightthickness=0, font=(FONT, 13))
        self.e_search.pack(side="left", fill="both", expand=True, padx=(0, 8))
        self._search_hint(True)
        self.e_search.bind("<FocusIn>", lambda e: self._search_hint(False))
        self.e_search.bind("<FocusOut>", lambda e: self._search_hint(not self.search_var.get()))
        self.e_search.bind("<Escape>", lambda e: (self.search_var.set(""), self.tree.focus_set()))
        self.search_var.trace_add("write", lambda *a: self._on_search())
        r.bind_all("<Command-f>", lambda e: (self.e_search.focus_set(), "break"))

        # ---- Govde: kategoriler | liste | detay ----
        body = tk.Frame(r, bg=BG0); body.pack(fill="both", expand=True, padx=16, pady=(0, 10))

        left = tk.Frame(body, bg=BG2, width=250); left.pack(side="left", fill="y"); left.pack_propagate(False)
        tk.Label(left, text="KATEGORİLER", bg=BG2, fg=SUB, anchor="w",
                 font=(FONT, 10, "bold")).pack(fill="x", padx=14, pady=(12, 6))
        cwrap = tk.Frame(left, bg=BG2); cwrap.pack(fill="both", expand=True)
        self.cat_tree = ttk.Treeview(cwrap, style="Cat.Treeview", columns=("n",), show="tree", selectmode="browse")
        self.cat_tree.column("#0", width=150, minwidth=100, stretch=True)
        self.cat_tree.column("n", width=58, minwidth=58, stretch=False, anchor="e")
        self.cat_tree.tag_configure("all", font=(FONT, 12, "bold"))
        self.cat_tree.tag_configure("cnt", foreground=SUB)
        csb = ttk.Scrollbar(cwrap, orient="vertical", command=self.cat_tree.yview, style="Dark.Vertical.TScrollbar")
        self.cat_tree.configure(yscrollcommand=csb.set)
        csb.pack(side="right", fill="y"); self.cat_tree.pack(side="left", fill="both", expand=True)
        self.cat_tree.bind("<<TreeviewSelect>>", self._on_cat_select)
        self.cat_tree.bind("<Configure>", lambda e: self._fit_cols(self.cat_tree, "n", 64, e.width))

        self.detail = tk.Frame(body, bg=BG1, width=330); self.detail.pack(side="right", fill="y")
        self.detail.pack_propagate(False)
        self._build_detail()

        mid = tk.Frame(body, bg=BG2); mid.pack(side="left", fill="both", expand=True, padx=10)
        self.lbl_list = tk.Label(mid, text="", bg=BG2, fg=SUB, anchor="w", font=(FONT, 10, "bold"))
        self.lbl_list.pack(fill="x", padx=14, pady=(12, 6))
        twrap = tk.Frame(mid, bg=BG2); twrap.pack(fill="both", expand=True)
        self.tree = ttk.Treeview(twrap, style="Chan.Treeview", columns=("info",), show="tree", selectmode="browse")
        self.tree.column("#0", width=400, stretch=True)
        self.tree.column("info", width=90, stretch=False, anchor="e")
        self.tree.tag_configure("odd", background=ROWA)
        sb = ttk.Scrollbar(twrap, orient="vertical", command=self.tree.yview, style="Dark.Vertical.TScrollbar")
        sb.pack(side="right", fill="y"); self.tree.pack(side="left", fill="both", expand=True)
        self._lazy(self.tree, sb, self._item_logo_url)
        self.tree.bind("<Configure>", lambda e: self._fit_cols(self.tree, "info", 90, e.width), add="+")
        self.tree.bind("<Double-1>", lambda e: self.tree.identify_row(e.y) and self.play_selected())
        self.tree.bind("<Return>", lambda e: self.play_selected())
        self.tree.bind("<<TreeviewSelect>>", lambda e: self._schedule_detail())

        # ---- Durum cubugu ----
        self.status = tk.Label(r, text="", bg=BG1, fg=SUB, anchor="w", font=(FONT, 11))
        self.status.pack(fill="x", ipady=4)
        global set_status
        set_status = lambda t: (self.status.config(text="   " + t), self.root.update_idletasks())
        set_status("Hazır" + ("" if find_vlc() else "   ·   DİKKAT: VLC bulunamadı (videolan.org)"))

        # baslangic degerleri
        self.e_server.insert(0, cfg.get("server") or "http://nexa4k.space:8080")
        self.e_user.insert(0, cfg.get("username", ""))
        self.e_pass.insert(0, cfg.get("password", ""))
        self.e_pass.bind("<Return>", lambda e: self.connect())
        self.set_mode("live")
        self._detail_empty("Hoş geldiniz", "Giriş bilgilerinizi girip BAĞLAN'a basın.")

    def _fit_cols(self, tree, col, colw, total):
        """Sag sutun her zaman gorunsun: ilk sutunu kalan genislige ayarla."""
        if total > colw + 40:
            tree.column(col, width=colw)
            tree.column("#0", width=total - colw - 2)

    def _entry(self, parent, show=None):
        return tk.Entry(parent, bg=INPUT, fg=TXT, insertbackground=TXT, bd=0, font=(FONT, 13), show=show,
                        highlightthickness=1, highlightbackground=LINE, highlightcolor=ACCENT)

    def _check(self, parent, text, var, cmd=None):
        return tk.Checkbutton(parent, text=text, bg=BG1, fg=SUB, selectcolor=BG2, activebackground=BG1,
                              activeforeground=TXT, variable=var, command=cmd, bd=0,
                              highlightthickness=0, font=(FONT, 11))

    def _toggle_pw(self):
        self.e_pass.config(show="" if self.show_var.get() else "•")

    def _search_hint(self, on):
        if on and not self.search_var.get():
            self._hint = True
            self.e_search.config(fg=SUB); self.e_search.insert(0, SEARCH_HINT)
        elif not on and getattr(self, "_hint", False):
            self._hint = False
            self.e_search.delete(0, "end"); self.e_search.config(fg=TXT)

    def search_text(self):
        return "" if getattr(self, "_hint", False) else self.search_var.get().strip().lower()

    # ---------------------------------------------------------- detay paneli
    def _build_detail(self):
        d = self.detail
        box = tk.Frame(d, bg=BG1, width=DETAIL_IMG[0], height=DETAIL_IMG[1])
        box.pack(padx=20, pady=(20, 10)); box.pack_propagate(False)
        self.d_img = tk.Label(box, bg=BG1)
        self.d_img.place(relx=0.5, rely=0.5, anchor="center")
        self.d_title = tk.Label(d, text="", bg=BG1, fg=TXT, font=(FONT, 18, "bold"),
                                wraplength=290, justify="left", anchor="w")
        self.d_title.pack(fill="x", padx=20)
        self.d_meta = tk.Label(d, text="", bg=BG1, fg=GOLD, font=(FONT, 12), wraplength=290, justify="left", anchor="w")
        self.d_meta.pack(fill="x", padx=20, pady=(4, 0))
        tk.Frame(d, bg=LINE, height=1).pack(fill="x", padx=20, pady=12)
        self.d_head = tk.Label(d, text="", bg=BG1, fg=SUB, font=(FONT, 10, "bold"), anchor="w")
        self.d_head.pack(fill="x", padx=20)
        self.d_desc = tk.Label(d, text="", bg=BG1, fg=TXT, font=(FONT, 12), wraplength=290,
                               justify="left", anchor="nw")
        self.d_desc.pack(fill="both", expand=True, padx=20, pady=(4, 0))
        self.d_play = FlatButton(d, "▶   OYNAT", self.play_selected, ACCENT, "white", "#4f96ff",
                                 font=(FONT, 14, "bold"))

    def _detail_empty(self, title, text):
        self._detail_token += 1
        self.d_img.config(image="", text="")
        if getattr(self, "_head_icon", None):
            self.d_img.config(image=self._head_icon)
        self.d_title.config(text=title); self.d_meta.config(text="")
        self.d_head.config(text=""); self.d_desc.config(text=text)
        self.d_play.pack_forget()

    def _schedule_detail(self):
        if self._detail_job:
            self.root.after_cancel(self._detail_job)
        self._detail_job = self.root.after(120, self._show_detail)

    def _selected_item(self):
        sel = self.tree.selection()
        if not sel:
            return None
        try:
            return self.filtered[int(sel[0])]
        except (ValueError, IndexError):
            return None

    def _show_detail(self):
        self._detail_job = None
        it = self._selected_item()
        if not it:
            return
        self._detail_token += 1
        tok = self._detail_token
        mode = self.mode
        url = self._item_logo_url(it)
        self.d_title.config(text=str(it.get("name", "")))
        self._set_detail_img(tok, url)
        self.d_play.config(text="▶   OYNAT" if mode != "series" else "☰   BÖLÜMLER")
        self.d_play.pack(side="bottom", fill="x", padx=20, pady=20, ipady=10)
        rating = fnum(it.get("rating"))
        if mode == "live":
            num = it.get("num")
            self.d_meta.config(text=("Kanal %s" % num) if num else "")
            self.d_head.config(text="YAYIN AKIŞI"); self.d_desc.config(text="Yükleniyor…")
            self._bg(lambda: self._fetch_epg(it), lambda txt: tok == self._detail_token and self.d_desc.config(text=txt))
        elif mode == "vod":
            self.d_meta.config(text=("★ %.1f" % rating) if rating else "")
            self.d_head.config(text="KONU"); self.d_desc.config(text="Yükleniyor…")
            self._bg(lambda: self._fetch_vod(it), lambda res: tok == self._detail_token and self._apply_vod(res))
        else:
            parts = [("★ %.1f" % rating) if rating else "", str(it.get("releaseDate") or it.get("release_date") or "")[:4],
                     str(it.get("genre") or "")]
            self.d_meta.config(text="   ·   ".join(p for p in parts if p))
            plot = str(it.get("plot") or "").strip()
            cast = str(it.get("cast") or "").strip()
            txt = (plot or "Açıklama yok.") + (("\n\nOyuncular: " + cast) if cast else "")
            self.d_head.config(text="KONU"); self.d_desc.config(text=self._clip(txt))

    def _set_detail_img(self, tok, url):
        img = self.images.get(url, DETAIL_IMG, False, on_ready=lambda: self._set_detail_img(tok, url))
        if tok != self._detail_token:
            return
        if img:
            self.d_img.config(image=img, text="")
        elif url and (url, DETAIL_IMG, False) in self.images.cache:   # yuklenemedi
            self.d_img.config(image=getattr(self, "_head_icon", None) or "", text="")
        else:
            self.d_img.config(image="", text="", fg=SUB)

    def _clip(self, t, n=700):
        t = " ".join(t.split(" "))
        return t if len(t) <= n else t[:n].rsplit(" ", 1)[0] + "…"

    def _bg(self, work, done):
        def run():
            try:
                res = work()
            except Exception:
                res = None
            self.ui(lambda: done(res))
        threading.Thread(target=run, daemon=True).start()

    def _fetch_epg(self, it):
        r = api_get(self.base, self.user, self.pw, "get_short_epg",
                    "&stream_id=%s&limit=4" % it.get("stream_id"))
        lst = (r or {}).get("epg_listings") or []
        out = []
        for i, e in enumerate(lst[:4]):
            def hm(ts, s):
                try:
                    return datetime.datetime.fromtimestamp(int(ts)).strftime("%H:%M")
                except (TypeError, ValueError):
                    return str(s or "")[11:16]
            t = "%s–%s" % (hm(e.get("start_timestamp"), e.get("start")), hm(e.get("stop_timestamp"), e.get("end")))
            title = b64(e.get("title"))
            line = ("ŞİMDİ   " if i == 0 else "") + t + "   " + title
            if i == 0:
                desc = b64(e.get("description"))
                if desc:
                    line += "\n" + self._clip(desc, 260)
                line += "\n"
            out.append(line)
        return "\n".join(out) if out else "Bu kanal için yayın akışı yok."

    def _fetch_vod(self, it):
        return api_get(self.base, self.user, self.pw, "get_vod_info", "&vod_id=%s" % it.get("stream_id"))

    def _apply_vod(self, res):
        info = (res or {}).get("info") or {}
        if not isinstance(info, dict):
            info = {}
        rating = fnum(info.get("rating"))
        dur = str(info.get("duration") or "")
        if dur.count(":") == 2:
            h, m, _ = dur.split(":")
            dur = ("%ds %ddk" % (int(h), int(m))) if int(h) else ("%ddk" % int(m))
        parts = [("★ %.1f" % rating) if rating else "", str(info.get("releasedate") or "")[:4], dur,
                 str(info.get("genre") or "")]
        meta = "   ·   ".join(p for p in parts if p)
        if meta:
            self.d_meta.config(text=meta)
        plot = str(info.get("plot") or info.get("description") or "").strip()
        extra = []
        if info.get("director"):
            extra.append("Yönetmen: " + str(info["director"]))
        if info.get("cast"):
            extra.append("Oyuncular: " + str(info["cast"]))
        txt = (plot or "Açıklama yok.") + ("\n\n" + "\n".join(extra) if extra else "")
        self.d_desc.config(text=self._clip(txt))

    # ---------------------------------------------------------- tembel gorsel yukleme
    def _lazy(self, tree, sb, url_for):
        tree._url_for = url_for; tree._job = None; tree._done = set(); tree._order = None
        tree.configure(yscrollcommand=lambda a, b: (sb.set(a, b), self._schedule_lazy(tree)))
        tree.bind("<Configure>", lambda e: self._schedule_lazy(tree), add="+")

    def _schedule_lazy(self, tree):
        if tree._job is None:
            tree._job = self.root.after(60, lambda: self._load_visible(tree))

    def _load_visible(self, tree):
        tree._job = None
        try:
            iid = tree.identify_row(4)
        except tk.TclError:
            return
        if not iid:
            return
        if tree._order is None:   # ekrandaki sira (acik alt dugumler dahil)
            order = []
            def walk(parent):
                for c in tree.get_children(parent):
                    order.append(c)
                    if tree.item(c, "open"):
                        walk(c)
            walk("")
            tree._order = (order, {c: i for i, c in enumerate(order)})
        order, pos = tree._order
        start = pos.get(iid, 0)
        for iid in order[start:start + tree.winfo_height() // 40 + 2]:
            if iid not in tree._done:
                url = tree._url_for(iid)
                if not url:
                    tree._done.add(iid)
                else:
                    img = self.images.get(url, LIST_IMG, True, on_ready=lambda t=tree: self._schedule_lazy(t))
                    if img is not None:
                        tree.item(iid, image=img); tree._done.add(iid)
                    elif (url, LIST_IMG, True) in self.images.cache:
                        tree._done.add(iid)   # yuklenemedi: yer tutucu kalsin

    def _item_logo_url(self, it_or_iid):
        it = it_or_iid
        if isinstance(it_or_iid, str):
            try:
                it = self.filtered[int(it_or_iid)]
            except (ValueError, IndexError):
                return None
        u = it.get("stream_icon") or it.get("cover") or ""
        return u if isinstance(u, str) and u.startswith("http") else None

    # ---------------------------------------------------------- mantik
    def normalize_server(self, s):
        s = s.strip()
        if not s.startswith("http://") and not s.startswith("https://"):
            s = "http://" + s
        return s.rstrip("/")

    def set_mode(self, m):
        self.mode = m
        for k, b in self.mode_btns.items():
            if k == m:
                b.config(bg=ACCENT, fg="white", hover="#4f96ff")
            else:
                b.config(bg=INPUT, fg=SUB, hover=HOVER)
        if self.live_all or self.vod_all or self.ser_all:
            self.fill_categories(); self.fill_channels()
            self._detail_empty(MODES[m], "Listeden bir öğe seçin.\nÇift tıklayınca VLC'de açılır.")

    def mode_data(self):
        return {"live": (self.live_all, self.live_cats),
                "vod": (self.vod_all, self.vod_cats),
                "series": (self.ser_all, self.ser_cats)}[self.mode]

    def _on_cat_select(self, e=None):
        sel = self.cat_tree.selection()
        if sel and sel[0] != self.cur_cat:
            self.cur_cat = sel[0]
            self.fill_channels()

    def fill_categories(self):
        items, cats = self.mode_data()
        counts = {}
        for it in items:
            k = str(it.get("category_id"))
            counts[k] = counts.get(k, 0) + 1
        t = self.cat_tree
        t.delete(*t.get_children())
        t.insert("", "end", iid="all", text="  Tümü", values=("%d  " % len(items),), tags=("all",))
        for cid in sorted(cats, key=lambda k: cats[k].casefold()):
            t.insert("", "end", iid="c" + str(cid), text="  " + cats[cid], values=("%d  " % counts.get(str(cid), 0),), tags=("cnt",))
        self.cur_cat = "all"
        t.selection_set("all"); t.see("all")

    def _on_search(self):
        if getattr(self, "_hint", False):
            return
        if self._search_job:
            self.root.after_cancel(self._search_job)
        self._search_job = self.root.after(200, self.fill_channels)

    def fill_channels(self):
        self._search_job = None
        allitems, cats = self.mode_data()
        selcid = None if self.cur_cat == "all" else self.cur_cat[1:]
        search = self.search_text()
        self.filtered = [it for it in allitems
                         if (selcid is None or str(it.get("category_id")) == selcid)
                         and (not search or search in str(it.get("name", "")).lower())]
        self.images.trim()
        t = self.tree
        t.delete(*t.get_children())
        t._done = set(); t._order = None
        for i, it in enumerate(self.filtered):
            if self.mode == "live":
                info = str(it.get("num") or "")
            else:
                rt = fnum(it.get("rating"))
                info = ("★ %.1f" % rt) if rt else ""
            t.insert("", "end", iid=str(i), text="   " + str(it.get("name", "")), image=self.ph,
                     values=(info + "   ",), tags=("odd",) if i % 2 else ())
        t.yview_moveto(0)
        self._schedule_lazy(t)
        catname = "Tümü" if selcid is None else cats.get(selcid, "")
        self.lbl_list.config(text=("%s  ·  %s  ·  %d" % (MODES[self.mode].upper(), catname.upper(), len(self.filtered))))
        set_status("%d öğe  ·  %s" % (len(self.filtered), MODES[self.mode]))

    def connect(self):
        self.base = self.normalize_server(self.e_server.get())
        self.user = self.e_user.get().strip()
        self.pw = self.e_pass.get()
        if self.base in ("http://", "https://") or not self.user:
            messagebox.showinfo(APP_NAME, "Sunucu ve kullanıcı adı gerekli."); return
        set_status("Bağlanılıyor…")
        self.b_connect.config(state="disabled", text="BAĞLANIYOR…")
        threading.Thread(target=self._connect_worker, daemon=True).start()

    def _connect_worker(self):
        try:
            info = api_get(self.base, self.user, self.pw)
            if not info or not info.get("user_info"):
                raise Exception("Sunucudan geçerli yanıt alınamadı. Sunucu/port doğru mu?")
            if str(info["user_info"].get("auth")) != "1":
                raise Exception("Giriş başarısız (kullanıcı adı/şifre hatalı veya hesap pasif).")
            ui = info["user_info"]
            exp = ui.get("exp_date")
            try:
                exptxt = datetime.datetime.fromtimestamp(int(exp)).strftime("%d.%m.%Y")
            except (TypeError, ValueError):
                exptxt = "Sınırsız"
            acct = "Bitiş: %s\nBağlantı: %s / %s" % (exptxt, ui.get("active_cons"), ui.get("max_connections"))

            def fetch(action):
                try:
                    r = api_get(self.base, self.user, self.pw, action)
                    return r if isinstance(r, list) else []
                except Exception:
                    return []
            self.ui(lambda: set_status("Kanallar yükleniyor…"))
            lc = {str(c["category_id"]): str(c["category_name"]) for c in fetch("get_live_categories")}
            la = fetch("get_live_streams")
            self.ui(lambda: set_status("Filmler yükleniyor…"))
            vc = {str(c["category_id"]): str(c["category_name"]) for c in fetch("get_vod_categories")}
            va = fetch("get_vod_streams")
            self.ui(lambda: set_status("Diziler yükleniyor…"))
            sc = {str(c["category_id"]): str(c["category_name"]) for c in fetch("get_series_categories")}
            sa = fetch("get_series")

            def done():
                self.lbl_state.config(text="● AKTİF")
                self.lbl_acct.config(text=acct)
                self.live_cats, self.live_all = lc, la
                self.vod_cats, self.vod_all = vc, va
                self.ser_cats, self.ser_all = sc, sa
                if self.remember_var.get():
                    cfg["username"] = self.user; cfg["password"] = self.pw; cfg["remember"] = True
                else:
                    cfg["username"] = ""; cfg["password"] = ""; cfg["remember"] = False
                cfg["server"] = self.e_server.get(); cfg["format"] = self.fmt_var.get()
                save_config(cfg)
                self.set_mode("live")
                set_status("Bağlandı  ·  Canlı: %d   Film: %d   Dizi: %d" % (len(la), len(va), len(sa)))
                self.b_connect.config(state="normal", text="YENİLE")
            self.ui(done)
        except Exception as e:
            msg = str(e)
            def fail():
                messagebox.showerror("Bağlantı Hatası", msg)
                set_status("Bağlantı hatası.")
                self.b_connect.config(state="normal", text="BAĞLAN")
            self.ui(fail)

    def play_selected(self):
        it = self._selected_item()
        if not it:
            return
        fmt = self.fmt_var.get() or "ts"
        u = urllib.parse.quote(self.user); p = urllib.parse.quote(self.pw)
        if self.mode == "live":
            play_url("%s/live/%s/%s/%s.%s" % (self.base, u, p, it["stream_id"], fmt))
        elif self.mode == "vod":
            ext = it.get("container_extension") or "mp4"
            play_url("%s/movie/%s/%s/%s.%s" % (self.base, u, p, it["stream_id"], ext))
        else:
            self.show_episodes(it)

    # ---------------------------------------------------------- diziler
    def show_episodes(self, series):
        set_status("Bölümler yükleniyor: " + str(series.get("name", "")))
        def worker():
            try:
                info = api_get(self.base, self.user, self.pw, "get_series_info", "&series_id=" + str(series["series_id"]))
                episodes = (info or {}).get("episodes") or {}
                if isinstance(episodes, list):   # bazi paneller liste doner
                    episodes = {str(i + 1): s for i, s in enumerate(episodes)}
                def num(x):
                    try: return int(x)
                    except (TypeError, ValueError): return 0
                seasons = []
                for season in sorted(episodes, key=num):
                    eps = sorted(episodes[season] or [], key=lambda e: num(e.get("episode_num")))
                    seasons.append((season, eps))
                self.ui(lambda: self._episode_dialog(series, seasons))
            except Exception as e:
                msg = str(e)
                self.ui(lambda: messagebox.showerror("Hata", msg))
        threading.Thread(target=worker, daemon=True).start()

    def _episode_dialog(self, series, seasons):
        if not any(eps for _, eps in seasons):
            messagebox.showinfo(APP_NAME, "Bölüm bulunamadı."); return
        set_status(str(series.get("name", "")))
        dlg = tk.Toplevel(self.root); dlg.title(str(series.get("name", ""))); dlg.configure(bg=BG0)
        dlg.geometry("820x640"); dlg.minsize(640, 420)
        top = tk.Frame(dlg, bg=BG1); top.pack(fill="x")
        cover = tk.Label(top, bg=BG1); cover.pack(side="left", padx=16, pady=14)
        def set_cover():
            img = self.images.get(series.get("cover"), (90, 130), False, on_ready=set_cover)
            if img and cover.winfo_exists():
                cover.config(image=img)
        set_cover()
        info = tk.Frame(top, bg=BG1); info.pack(side="left", fill="both", expand=True, pady=14)
        tk.Label(info, text=str(series.get("name", "")), bg=BG1, fg=TXT, font=(FONT, 20, "bold"),
                 anchor="w", wraplength=600, justify="left").pack(fill="x")
        total = sum(len(e) for _, e in seasons)
        tk.Label(info, text="%d sezon  ·  %d bölüm" % (len(seasons), total), bg=BG1, fg=SUB,
                 font=(FONT, 12), anchor="w").pack(fill="x", pady=(4, 0))

        wrap = tk.Frame(dlg, bg=BG2); wrap.pack(fill="both", expand=True)
        tree = ttk.Treeview(wrap, style="Chan.Treeview", columns=("info",), show="tree", selectmode="browse")
        tree.column("#0", width=500, stretch=True); tree.column("info", width=90, stretch=False, anchor="e")
        tree.tag_configure("season", font=(FONT, 13, "bold"), foreground=GOLD)
        sb = ttk.Scrollbar(wrap, orient="vertical", command=tree.yview, style="Dark.Vertical.TScrollbar")
        sb.pack(side="right", fill="y"); tree.pack(side="left", fill="both", expand=True)
        flat = {}
        for season, eps in seasons:
            sid = tree.insert("", "end", text="  %s. Sezon" % season, open=True, tags=("season",),
                              values=("%d bölüm   " % len(eps),))
            for ep in eps:
                iid = "e%d" % len(flat); flat[iid] = ep
                einfo = ep.get("info") if isinstance(ep.get("info"), dict) else {}
                dur = str(einfo.get("duration") or "")
                if dur.count(":") == 2:
                    h, m, _ = dur.split(":"); dur = "%ddk" % (int(h) * 60 + int(m))
                title = str(ep.get("title") or "")
                tree.insert(sid, "end", iid=iid, image=self.ph,
                            text="   %s. Bölüm   %s" % (ep.get("episode_num"), title), values=(dur + "   ",))
        def url_for(iid):
            ep = flat.get(iid)
            if not ep:
                return None
            ei = ep.get("info") if isinstance(ep.get("info"), dict) else {}
            u = ei.get("movie_image") or ""
            return u if isinstance(u, str) and u.startswith("http") else None
        self._lazy(tree, sb, url_for)
        self._schedule_lazy(tree)

        def play_ep(*a):
            s = tree.selection()
            if not s or s[0] not in flat:
                return
            ep = flat[s[0]]
            u = urllib.parse.quote(self.user); p = urllib.parse.quote(self.pw)
            ext = ep.get("container_extension") or "mp4"
            play_url("%s/series/%s/%s/%s.%s" % (self.base, u, p, ep["id"], ext))
        tree.bind("<Double-1>", lambda e: tree.identify_row(e.y) and play_ep())
        tree.bind("<Return>", play_ep)
        FlatButton(dlg, "▶   OYNAT", play_ep, ACCENT, "white", "#4f96ff",
                   font=(FONT, 14, "bold")).pack(fill="x", ipady=10)
        first = next(iter(flat), None)
        if first:
            tree.selection_set(first); tree.focus(first); tree.focus_set()


def main():
    if REMOTE_SERVER:
        cfg["server"] = REMOTE_SERVER
    root = tk.Tk(className=APP_NAME)
    try:   # Dock / pencere ikonu
        ico = os.path.join(SCRIPT_DIR, "icon.png")
        if os.path.exists(ico):
            root._icon = tk.PhotoImage(file=ico)
            root.iconphoto(True, root._icon)
    except Exception:
        pass
    App(root)
    root.mainloop()


if __name__ == "__main__":
    check_update()   # guncelleme varsa indirir ve yeniden baslar
    main()
