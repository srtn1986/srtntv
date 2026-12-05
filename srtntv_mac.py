#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# ============================================================
#  SRTN TV - macOS Xtream Codes Oynatici
#  Python 3 + Tkinter + VLC
# ============================================================
import os, sys, json, threading, subprocess, datetime, queue
import urllib.request, urllib.parse, urllib.error
import tkinter as tk
from tkinter import ttk, messagebox

APP_NAME = "SRTN TV"
SCRIPT_VERSION = 3   # update_mac.json "version" ile ayni tutun
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
CONFIG_PATH = os.path.join(SCRIPT_DIR, "config.json")
UPDATE_URL_FILE = os.path.join(SCRIPT_DIR, "update_url.txt")
UA = "okhttp/4.9.3"

# ---------------- Tema ----------------
BG0 = "#12141b"; BG1 = "#1a1d26"; BG2 = "#161820"
ROWA = "#1c1f29"; ACCENT = "#3b82f6"; ACCENTDIM = "#253d6e"
TXT = "#ecedf4"; SUB = "#969dad"; INPUT = "#222632"; OKC = "#4ac97e"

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
            raise LoginError("Giris basarisiz (kullanici adi/sifre hatali veya hesap pasif).")
        raise Exception("Sunucu hatasi: HTTP %s" % e.code)
    except urllib.error.URLError as e:
        raise Exception("Sunucuya ulasilamadi: %s" % getattr(e, "reason", e))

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
        messagebox.showwarning("VLC yok", "Oynatma icin VLC gerekli.\nhttps://www.videolan.org/ adresinden kurun.")
        return
    try:
        subprocess.Popen(["open", "-a", "VLC", url])
        set_status("Oynatiliyor...")
    except Exception as e:
        messagebox.showerror("Hata", str(e))

# ---------------- macOS uyumlu duz dugme ----------------
class FlatButton(tk.Label):
    """macOS'ta tk.Button arka plan rengini yok sayar; Label ile taklit."""
    def __init__(self, parent, text, command, bg, fg, hover, font=("Helvetica", 11)):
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

# ============================================================
#  UYGULAMA
# ============================================================
class App:
    def __init__(self, root):
        self.root = root
        self.base = ""; self.user = ""; self.pw = ""
        self.live_cats = {}; self.vod_cats = {}; self.ser_cats = {}
        self.live_all = []; self.vod_all = []; self.ser_all = []
        self.mode = "live"
        self.filtered = []
        self.cur_cat = "[ TUMU ]"
        self._uiq = queue.Queue()   # is parcaciklarindan arayuze guvenli gecis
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
        self.root.after(50, self._poll_ui)

    # ---- arayuz ----
    def build_ui(self):
        r = self.root
        r.title(APP_NAME)
        r.configure(bg=BG0)
        r.geometry("1060x700")
        r.minsize(880, 560)

        # Header
        head = tk.Frame(r, bg=BG1, height=118); head.pack(fill="x"); head.pack_propagate(False)
        tk.Label(head, text="SRTN  TV", bg=BG1, fg=TXT, font=("Helvetica", 18, "bold")).place(x=16, y=10)
        tk.Frame(head, bg=ACCENT, width=9, height=9).place(x=132, y=22)

        def lbl(parent, t, x, y):
            return tk.Label(parent, text=t, bg=BG1, fg=SUB, font=("Helvetica", 9)).place(x=x, y=y)

        lbl(head, "SUNUCU", 16, 46)
        self.e_server = self._entry(head, 300); self.e_server.place(x=16, y=66)
        lbl(head, "KULLANICI", 330, 46)
        self.e_user = self._entry(head, 170); self.e_user.place(x=330, y=66)
        lbl(head, "SIFRE", 512, 46)
        self.e_pass = self._entry(head, 170, show="*"); self.e_pass.place(x=512, y=66)

        self.show_var = tk.IntVar()
        tk.Checkbutton(head, text="Goster", bg=BG1, fg=SUB, selectcolor=BG2, activebackground=BG1,
                       activeforeground=SUB, variable=self.show_var, command=self._toggle_pw,
                       bd=0, highlightthickness=0).place(x=512, y=92)
        self.remember_var = tk.IntVar(value=1 if cfg.get("remember", True) else 0)
        tk.Checkbutton(head, text="Hatirla", bg=BG1, fg=SUB, selectcolor=BG2, activebackground=BG1,
                       activeforeground=SUB, variable=self.remember_var, bd=0, highlightthickness=0).place(x=600, y=92)

        self.b_connect = FlatButton(head, "BAGLAN", self.connect, ACCENT, "white", "#4f96ff",
                                    font=("Helvetica", 12, "bold"))
        self.b_connect.place(x=700, y=62, width=120, height=36)
        self.lbl_acct = tk.Label(head, text="", bg=BG1, fg=OKC, font=("Helvetica", 9), justify="left")
        self.lbl_acct.place(x=840, y=46)

        # Mod seridi
        modebar = tk.Frame(r, bg=BG0, height=46); modebar.pack(fill="x"); modebar.pack_propagate(False)
        self.b_live = self._modebtn(modebar, "Canli TV", lambda: self.set_mode("live")); self.b_live.place(x=16, y=8, width=118, height=30)
        self.b_vod = self._modebtn(modebar, "Filmler", lambda: self.set_mode("vod")); self.b_vod.place(x=140, y=8, width=118, height=30)
        self.b_ser = self._modebtn(modebar, "Diziler", lambda: self.set_mode("series")); self.b_ser.place(x=264, y=8, width=118, height=30)
        tk.Label(modebar, text="FORMAT", bg=BG0, fg=SUB, font=("Helvetica", 9)).place(x=760, y=4)
        self.fmt_var = tk.StringVar(value=cfg.get("format", "ts"))
        self.cmb_fmt = ttk.Combobox(modebar, textvariable=self.fmt_var, values=["ts", "m3u8"],
                                    state="readonly", width=7); self.cmb_fmt.place(x=760, y=16)
        self.cmb_fmt.bind("<<ComboboxSelected>>", lambda e: (cfg.__setitem__("format", self.fmt_var.get()), save_config(cfg)))

        # Govde
        body = tk.Frame(r, bg=BG0); body.pack(fill="both", expand=True)
        left = tk.Frame(body, bg=BG2, width=260); left.pack(side="left", fill="y"); left.pack_propagate(False)
        tk.Label(left, text="  KATEGORILER", bg=BG1, fg=SUB, anchor="w",
                 font=("Helvetica", 9, "bold")).pack(fill="x", ipady=5)
        self.lst_cat = self._listbox(left); self.lst_cat.pack(fill="both", expand=True)
        self.lst_cat.bind("<<ListboxSelect>>", self._on_cat_select)

        right = tk.Frame(body, bg=BG2); right.pack(side="left", fill="both", expand=True)
        searchbar = tk.Frame(right, bg=BG1, height=42); searchbar.pack(fill="x"); searchbar.pack_propagate(False)
        tk.Label(searchbar, text="Ara:", bg=BG1, fg=SUB, font=("Helvetica", 10)).pack(side="left", padx=(10, 4))
        self.search_var = tk.StringVar()
        self.search_var.trace_add("write", lambda *a: self.fill_channels())
        e = tk.Entry(searchbar, textvariable=self.search_var, bg=INPUT, fg=TXT, insertbackground=TXT,
                     bd=0, font=("Helvetica", 11)); e.pack(side="left", fill="x", expand=True, padx=(0, 10), pady=7)
        self.lst_chan = self._listbox(right); self.lst_chan.pack(fill="both", expand=True)
        self.lst_chan.bind("<Double-Button-1>", lambda e: self.play_selected())
        self.lst_chan.bind("<Return>", lambda e: self.play_selected())

        # Durum
        self.status = tk.Label(r, text="Hazir" + ("" if find_vlc() else "  -  DIKKAT: VLC bulunamadi"),
                               bg=BG1, fg=SUB, anchor="w", font=("Helvetica", 9))
        self.status.pack(fill="x", ipady=3)
        global set_status
        set_status = lambda t: (self.status.config(text="  " + t), self.root.update_idletasks())

        # baslangic degerleri
        self.e_server.insert(0, cfg.get("server") or "http://nexa4k.space:8080")
        self.e_user.insert(0, cfg.get("username", ""))
        self.e_pass.insert(0, cfg.get("password", ""))
        self.set_mode("live")
        self.e_pass.bind("<Return>", lambda e: self.connect())

    def _entry(self, parent, w, show=None):
        return tk.Entry(parent, bg=INPUT, fg=TXT, insertbackground=TXT, bd=0,
                        font=("Helvetica", 11), show=show, width=0,
                        highlightthickness=1, highlightbackground="#2c3040")

    def _modebtn(self, parent, text, cmd):
        return FlatButton(parent, text, cmd, INPUT, SUB, "#2c3242", font=("Helvetica", 11))

    def _listbox(self, parent):
        return tk.Listbox(parent, bg=BG2, fg=TXT, bd=0, highlightthickness=0,
                          selectbackground=ACCENTDIM, selectforeground="white",
                          activestyle="none", font=("Helvetica", 11), exportselection=False)

    def _toggle_pw(self):
        self.e_pass.config(show="" if self.show_var.get() else "*")

    # ---- mantik ----
    def normalize_server(self, s):
        s = s.strip()
        if not s.startswith("http://") and not s.startswith("https://"):
            s = "http://" + s
        return s.rstrip("/")

    def set_mode(self, m):
        self.mode = m
        for b in (self.b_live, self.b_vod, self.b_ser):
            b.config(bg=INPUT, fg=SUB, hover="#2c3242")
        {"live": self.b_live, "vod": self.b_vod, "series": self.b_ser}[m].config(bg=ACCENT, fg="white", hover="#4f96ff")
        if self.live_all or self.vod_all or self.ser_all:
            self.fill_categories(); self.fill_channels()

    def mode_data(self):
        return {"live": (self.live_all, self.live_cats),
                "vod": (self.vod_all, self.vod_cats),
                "series": (self.ser_all, self.ser_cats)}[self.mode]

    def _on_cat_select(self, e=None):
        sel = self.lst_cat.curselection()
        if not sel:
            return   # secim baska yere gecti; listeyi bozma
        name = self.lst_cat.get(sel[0])
        if name != self.cur_cat:
            self.cur_cat = name
            self.fill_channels()

    def fill_categories(self):
        _, cats = self.mode_data()
        self.lst_cat.delete(0, "end")
        self.lst_cat.insert("end", "[ TUMU ]")
        self._cat_names = ["[ TUMU ]"]
        for cid in sorted(cats, key=lambda k: cats[k]):
            self.lst_cat.insert("end", cats[cid])
            self._cat_names.append(cats[cid])
        self.lst_cat.selection_clear(0, "end"); self.lst_cat.selection_set(0)
        self.cur_cat = "[ TUMU ]"

    def fill_channels(self):
        allitems, cats = self.mode_data()
        selname = self.cur_cat
        search = self.search_var.get().strip().lower()
        selcid = None
        if selname and "TUMU" not in selname:
            for cid, nm in cats.items():
                if nm == selname:
                    selcid = str(cid); break
        self.filtered = []
        names = []
        for it in allitems:
            if selcid and str(it.get("category_id")) != selcid:
                continue
            nm = str(it.get("name", ""))
            if search and search not in nm.lower():
                continue
            self.filtered.append(it); names.append(nm)
        self.lst_chan.delete(0, "end")
        if names:
            self.lst_chan.insert("end", *names)
        md = {"live": "Canli TV", "vod": "Filmler", "series": "Diziler"}[self.mode]
        set_status("%d oge  -  %s" % (len(names), md))

    def connect(self):
        self.base = self.normalize_server(self.e_server.get())
        self.user = self.e_user.get().strip()
        self.pw = self.e_pass.get()
        if self.base in ("http://", "https://") or not self.user:
            messagebox.showinfo(APP_NAME, "Sunucu ve kullanici adi gerekli."); return
        set_status("Baglaniliyor...")
        self.b_connect.config(state="disabled")
        threading.Thread(target=self._connect_worker, daemon=True).start()

    def _connect_worker(self):
        try:
            info = api_get(self.base, self.user, self.pw)
            if not info or not info.get("user_info"):
                raise Exception("Sunucudan gecerli yanit alinamadi. Sunucu/port dogru mu?")
            if str(info["user_info"].get("auth")) != "1":
                raise Exception("Giris basarisiz (kullanici adi/sifre hatali veya hesap pasif).")
            ui = info["user_info"]
            exp = ui.get("exp_date")
            try:
                exptxt = datetime.datetime.fromtimestamp(int(exp)).strftime("%d.%m.%Y")
            except (TypeError, ValueError):
                exptxt = "Sinirsiz"
            acct = "AKTIF\nBitis: %s\nBaglanti: %s/%s" % (exptxt, ui.get("active_cons"), ui.get("max_connections"))

            def fetch(action):
                try:
                    r = api_get(self.base, self.user, self.pw, action)
                    return r if isinstance(r, list) else []
                except Exception:
                    return []
            lc = {str(c["category_id"]): str(c["category_name"]) for c in fetch("get_live_categories")}
            la = fetch("get_live_streams")
            vc = {str(c["category_id"]): str(c["category_name"]) for c in fetch("get_vod_categories")}
            va = fetch("get_vod_streams")
            sc = {str(c["category_id"]): str(c["category_name"]) for c in fetch("get_series_categories")}
            sa = fetch("get_series")

            def done():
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
                set_status("Baglandi  -  Canli: %d  Film: %d  Dizi: %d" % (len(la), len(va), len(sa)))
                self.b_connect.config(state="normal")
            self.ui(done)
        except Exception as e:
            msg = str(e)
            self.ui(lambda: (messagebox.showerror("Baglanti Hatasi", msg),
                                        set_status("Baglanti hatasi."), self.b_connect.config(state="normal")))

    def play_selected(self):
        sel = self.lst_chan.curselection()
        if not sel:
            return
        idx = sel[0]
        if idx >= len(self.filtered):
            return
        it = self.filtered[idx]
        fmt = self.fmt_var.get() or "ts"
        u = urllib.parse.quote(self.user); p = urllib.parse.quote(self.pw)
        if self.mode == "live":
            play_url("%s/live/%s/%s/%s.%s" % (self.base, u, p, it["stream_id"], fmt))
        elif self.mode == "vod":
            ext = it.get("container_extension") or "mp4"
            play_url("%s/movie/%s/%s/%s.%s" % (self.base, u, p, it["stream_id"], ext))
        else:
            self.show_episodes(it)

    def show_episodes(self, series):
        set_status("Bolumler yukleniyor: " + str(series.get("name", "")))
        def worker():
            try:
                info = api_get(self.base, self.user, self.pw, "get_series_info", "&series_id=" + str(series["series_id"]))
                eps = []
                episodes = (info or {}).get("episodes") or {}
                if isinstance(episodes, list):   # bazi paneller liste doner
                    episodes = {str(i + 1): s for i, s in enumerate(episodes)}
                def num(x):
                    try: return int(x)
                    except (TypeError, ValueError): return 0
                for season in sorted(episodes, key=num):
                    for ep in sorted(episodes[season], key=lambda e: num(e.get("episode_num"))):
                        eps.append(("S%s B%s  -  %s" % (season, ep.get("episode_num"), ep.get("title")), ep))
                self.ui(lambda: self._episode_dialog(series, eps))
            except Exception as e:
                msg = str(e)
                self.ui(lambda: messagebox.showerror("Hata", msg))
        threading.Thread(target=worker, daemon=True).start()

    def _episode_dialog(self, series, eps):
        if not eps:
            messagebox.showinfo(APP_NAME, "Bolum bulunamadi."); return
        dlg = tk.Toplevel(self.root); dlg.title(str(series.get("name", ""))); dlg.configure(bg=BG0)
        dlg.geometry("600x540")
        lb = self._listbox(dlg); lb.pack(fill="both", expand=True)
        for label, _ in eps:
            lb.insert("end", label)
        def play_ep(*a):
            s = lb.curselection()
            if not s:
                return
            ep = eps[s[0]][1]
            u = urllib.parse.quote(self.user); p = urllib.parse.quote(self.pw)
            ext = ep.get("container_extension") or "mp4"
            play_url("%s/series/%s/%s/%s.%s" % (self.base, u, p, ep["id"], ext))
        lb.bind("<Double-Button-1>", play_ep)
        lb.bind("<Return>", play_ep)
        btn = FlatButton(dlg, "OYNAT", play_ep, ACCENT, "white", "#4f96ff", font=("Helvetica", 12, "bold"))
        btn.pack(fill="x", ipady=8)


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
