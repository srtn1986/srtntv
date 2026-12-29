// SRTN TV - iPhone arka ucu. srtntv_app.py icindeki Api sinifinin karsiligi.
// Arayuzden gelen cagrilari (window.pywebview.api.*) yanitlar; UIKit'e bagli degildir.
import Foundation

struct PlayItem: Sendable {
    let url: URL
    let title: String
    let isLive: Bool
    let altURL: URL?      // canli yayinda diger bicim (ts <-> m3u8)
}

struct BackendError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

actor Backend {
    static let defaultServer = "http://nexa4k.space:8080"
    private static let recentMax = 16

    private var cfg: [String: Any]
    private let store: ConfigStore
    private let onPlay: @Sendable (PlayItem) async -> Void
    private let session: URLSession

    private var base = "", user = "", pw = ""
    private var loaded: [String: [String: Any]] = [:]
    private var rows: [String: [String: [Any]]] = [:]

    init(store: ConfigStore, onPlay: @escaping @Sendable (PlayItem) async -> Void) {
        self.store = store
        self.onPlay = onPlay
        self.cfg = store.load()
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpAdditionalHeaders = ["User-Agent": "okhttp/4.9.3", "Accept": "application/json"]
        session = URLSession(configuration: c)
    }

    /// Arayuzden gelen cagri. Yanit JSON metnidir (buyuk listelerde kopru boylesi daha hizli).
    func call(_ method: String, _ args: [Any]) async throws -> String {
        func arg(_ i: Int) -> Any? { i < args.count ? args[i] : nil }
        let result: Any
        switch method {
        case "get_state":       result = state()
        case "connect":         result = await connect(str(arg(0)), str(arg(1)), str(arg(2)), arg(3) as? Bool ?? true)
        case "load":            result = try await load(str(arg(0)))
        case "series_info":     result = await seriesInfo(str(arg(0)))
        case "vod_info":        result = await vodInfo(str(arg(0)))
        case "short_epg":       result = await shortEPG(str(arg(0)))
        case "play":            result = await play(str(arg(0)), str(arg(1)), str(arg(2)))
        case "play_episode":    result = await playEpisode(str(arg(0)), str(arg(1)), str(arg(2)), str(arg(3)))
        case "get_recent":      result = cfg["recent"] ?? []
        case "toggle_favorite": result = toggleFavorite(str(arg(0)), str(arg(1)))
        case "set_format":      result = setFormat(str(arg(0)))
        case "logout":          result = logout()
        default: throw BackendError(message: "Bilinmeyen çağrı: \(method)")
        }
        let data = try JSONSerialization.data(withJSONObject: result, options: [.fragmentsAllowed])
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: ag

    private func api(_ action: String? = nil, _ extra: String = "") async throws -> Any {
        var s = "\(base)/player_api.php?username=\(quote(user))&password=\(quote(pw))"
        if let action { s += "&action=\(action)" }
        guard let url = URL(string: s + extra) else { throw BackendError(message: "Sunucu adresi geçersiz.") }
        let (data, resp) = try await session.data(from: url)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw BackendError(message: "Sunucu hatası (\(h.statusCode))")
        }
        if data.isEmpty { return NSNull() }
        do { return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) }
        catch { throw BackendError(message: "Sunucudan geçerli yanıt alınamadı.") }
    }

    private func list(_ action: String) async throws -> [[String: Any]] {
        try await api(action) as? [[String: Any]] ?? []
    }

    // MARK: giris

    private func state() -> [String: Any] {
        ["server": nonEmpty(str(cfg["server"])) ?? Self.defaultServer,
         "username": str(cfg["username"]), "password": str(cfg["password"]),
         "remember": cfg["remember"] as? Bool ?? true,
         "format": nonEmpty(str(cfg["format"])) ?? "ts",
         "vlc": true, "favorites": favorites, "recent": cfg["recent"] ?? []]
    }

    private func connect(_ server: String, _ username: String, _ password: String, _ remember: Bool) async -> [String: Any] {
        base = normalizeServer(server)
        user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        pw = password
        guard !base.isEmpty, !user.isEmpty else { return fail("Sunucu ve kullanıcı adı gerekli.") }
        let reply: Any
        do { reply = try await api() }
        catch { return fail("Sunucuya ulaşılamadı: \(error.localizedDescription)") }
        guard let ui = (reply as? [String: Any])?["user_info"] as? [String: Any] else {
            return fail("Sunucudan geçerli yanıt alınamadı. Sunucu ve port doğru mu?")
        }
        guard str(ui["auth"]) == "1" else {
            return fail("Giriş başarısız: kullanıcı adı ya da şifre hatalı, veya hesap pasif.")
        }
        var exp = "Sınırsız"
        if let t = TimeInterval(str(ui["exp_date"])) {
            let f = DateFormatter(); f.dateFormat = "dd.MM.yyyy"
            exp = f.string(from: Date(timeIntervalSince1970: t))
        }
        cfg["server"] = server
        cfg["remember"] = remember
        cfg["username"] = remember ? user : ""
        cfg["password"] = remember ? pw : ""
        store.save(cfg)
        loaded = [:]; rows = [:]
        return ["ok": true, "account": ["status": nonEmpty(str(ui["status"])) ?? "Active", "exp": exp,
                                        "active": str(ui["active_cons"]), "max": str(ui["max_connections"])]]
    }

    private func logout() -> Bool {
        cfg["password"] = ""
        store.save(cfg)
        loaded = [:]; rows = [:]
        return true
    }

    // MARK: listeler

    private func load(_ mode: String) async throws -> [String: Any] {
        if let d = loaded[mode] { return d }
        let actions = ["live": ("get_live_categories", "get_live_streams"),
                       "vod": ("get_vod_categories", "get_vod_streams"),
                       "series": ("get_series_categories", "get_series")]
        guard let (catAction, itemAction) = actions[mode] else { throw BackendError(message: "Bilinmeyen tür") }
        let cats = try await list(catAction)
        let items = try await list(itemAction)
        let out: [[Any]] = items.map { it in
            switch mode {
            case "live":
                return [str(it["stream_id"]), str(it["name"]), str(it["stream_icon"]), str(it["category_id"])]
            case "vod":
                return [str(it["stream_id"]), str(it["name"]), str(it["stream_icon"]), str(it["category_id"]),
                        str(it["rating"]), Int(str(it["added"])) ?? 0, nonEmpty(str(it["container_extension"])) ?? "mp4"]
            default:
                return [str(it["series_id"]), str(it["name"]), str(it["cover"]), str(it["category_id"]),
                        str(it["rating"]), Int(str(it["last_modified"])) ?? 0, year(it["releaseDate"], it["release_date"])]
            }
        }
        rows[mode] = Dictionary(out.map { ($0[0] as! String, $0) }, uniquingKeysWith: { _, b in b })
        let res: [String: Any] = ["cats": cats.map { [str($0["category_id"]), str($0["category_name"])] }, "items": out]
        loaded[mode] = res
        return res
    }

    private func seriesInfo(_ id: String) async -> [String: Any] {
        let info: [String: Any]
        do { info = try await api("get_series_info", "&series_id=\(quote(id))") as? [String: Any] ?? [:] }
        catch { return fail(error.localizedDescription) }
        let meta = info["info"] as? [String: Any] ?? [:]

        // Cogu sunucu {"1": [...]} verir, bazilari [[...], [...]]
        var groups: [(String, [[String: Any]])] = []
        if let d = info["episodes"] as? [String: Any] {
            groups = d.map { ($0.key, $0.value as? [[String: Any]] ?? []) }
                .sorted { (Int($0.0) ?? 9999) < (Int($1.0) ?? 9999) }
        } else if let a = info["episodes"] as? [[[String: Any]]] {
            groups = a.enumerated().map { (nonEmpty(str($1.first?["season"])) ?? String($0 + 1), $1) }
        }
        let seasons: [[String: Any]] = groups.map { season, eps in
            ["season": season, "episodes": eps.map { ep -> [String: Any] in
                let e = ep["info"] as? [String: Any] ?? [:]
                return ["id": str(ep["id"]), "num": str(ep["episode_num"]), "title": str(ep["title"]),
                        "ext": nonEmpty(str(ep["container_extension"])) ?? "mp4",
                        "img": nonEmpty(str(e["movie_image"])) ?? str(e["cover_big"]),
                        "dur": str(e["duration"]), "plot": str(e["plot"])]
            }]
        }
        return ["ok": true, "seasons": seasons, "info": [
            "name": str(meta["name"]), "plot": str(meta["plot"]), "genre": str(meta["genre"]),
            "cast": str(meta["cast"]), "rating": str(meta["rating"]),
            "year": year(meta["releaseDate"], meta["release_date"]),
            "cover": str(meta["cover"]), "backdrop": firstString(meta["backdrop_path"])]]
    }

    private func vodInfo(_ id: String) async -> [String: Any] {
        let reply: Any
        do { reply = try await api("get_vod_info", "&vod_id=\(quote(id))") }
        catch { return fail(error.localizedDescription) }
        let i = (reply as? [String: Any])?["info"] as? [String: Any] ?? [:]
        return ["ok": true, "info": [
            "plot": nonEmpty(str(i["plot"])) ?? str(i["description"]), "genre": str(i["genre"]),
            "cast": nonEmpty(str(i["cast"])) ?? str(i["actors"]), "director": str(i["director"]),
            "rating": str(i["rating"]), "duration": str(i["duration"]),
            "year": year(i["releasedate"], i["release_date"]), "backdrop": firstString(i["backdrop_path"])]]
    }

    private func shortEPG(_ id: String) async -> [[String: Any]] {
        let r = try? await api("get_short_epg", "&stream_id=\(quote(id))&limit=2") as? [String: Any]
        let l = r?["epg_listings"] as? [[String: Any]] ?? []
        return l.prefix(2).map { e in
            let raw = str(e["title"])
            let title = Data(base64Encoded: raw).map { String(decoding: $0, as: UTF8.self) } ?? raw
            return ["title": title, "start": str(e["start_timestamp"]), "end": str(e["stop_timestamp"])]
        }
    }

    // MARK: oynatma

    private func streamURL(_ kind: String, _ id: String, _ ext: String) -> URL? {
        URL(string: "\(base)/\(kind)/\(quote(user))/\(quote(pw))/\(quote(id)).\(quote(ext))")
    }

    private func play(_ mode: String, _ id: String, _ format: String) async -> [String: Any] {
        let row = rows[mode]?[id]
        let name = str(row?[1])
        let item: PlayItem
        if mode == "live" {
            let f = format == "m3u8" ? "m3u8" : "ts"
            guard let url = streamURL("live", id, f) else { return fail("Yayın adresi geçersiz.") }
            item = PlayItem(url: url, title: name, isLive: true, altURL: streamURL("live", id, f == "ts" ? "m3u8" : "ts"))
        } else if mode == "vod" {
            guard let url = streamURL("movie", id, nonEmpty(str(row?[6])) ?? "mp4") else { return fail("Film adresi geçersiz.") }
            item = PlayItem(url: url, title: name, isLive: false, altURL: nil)
        } else {
            return fail("Bilinmeyen tür")
        }
        await onPlay(item)
        if let row { addRecent(["mode": mode, "id": id, "name": name, "icon": str(row[2]), "t": Int(Date().timeIntervalSince1970)]) }
        return ["ok": true]
    }

    private func playEpisode(_ id: String, _ ext: String, _ seriesID: String, _ label: String) async -> [String: Any] {
        guard let url = streamURL("series", id, nonEmpty(ext) ?? "mp4") else { return fail("Bölüm adresi geçersiz.") }
        let row = rows["series"]?[seriesID]
        let name = str(row?[1])
        await onPlay(PlayItem(url: url, title: [name, label].filter { !$0.isEmpty }.joined(separator: " · "), isLive: false, altURL: nil))
        addRecent(["mode": "series", "id": seriesID, "name": name, "icon": str(row?[2]), "sub": label,
                   "t": Int(Date().timeIntervalSince1970)])
        return ["ok": true]
    }

    // MARK: favori / son izlenen

    private var favorites: [String: [String]] {
        var f = ["live": [String](), "vod": [], "series": []]
        for (k, v) in cfg["favorites"] as? [String: [String]] ?? [:] { f[k] = v }
        return f
    }

    private func addRecent(_ entry: [String: Any]) {
        var rec = cfg["recent"] as? [[String: Any]] ?? []
        rec.removeAll { str($0["mode"]) == str(entry["mode"]) && str($0["id"]) == str(entry["id"]) }
        rec.insert(entry, at: 0)
        cfg["recent"] = Array(rec.prefix(Self.recentMax))
        store.save(cfg)
    }

    private func toggleFavorite(_ mode: String, _ id: String) -> [String: Any] {
        var f = favorites
        var l = f[mode] ?? []
        let on = !l.contains(id)
        if on { l.insert(id, at: 0) } else { l.removeAll { $0 == id } }
        f[mode] = l
        cfg["favorites"] = f
        store.save(cfg)
        return ["on": on, "favorites": f]
    }

    private func setFormat(_ f: String) -> String {
        if f == "ts" || f == "m3u8" { cfg["format"] = f; store.save(cfg) }
        return f
    }
}

// MARK: - kucuk yardimcilar

/// Sunucular ayni alani bazen sayi, bazen metin, bazen null gonderir.
func str(_ v: Any?) -> String {
    switch v {
    case let s as String: return s
    case let n as NSNumber: return n.stringValue
    default: return ""
    }
}
private func nonEmpty(_ s: String) -> String? { s.isEmpty ? nil : s }
private func fail(_ m: String) -> [String: Any] { ["ok": false, "error": m] }
private func year(_ a: Any?, _ b: Any?) -> String { String((nonEmpty(str(a)) ?? str(b)).prefix(4)) }
private func firstString(_ v: Any?) -> String { (v as? [Any]).map { str($0.first) } ?? str(v) }

private let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
private func quote(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? s }

private func normalizeServer(_ s: String) -> String {
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    let low = t.lowercased()
    if !t.isEmpty, !low.hasPrefix("http://"), !low.hasPrefix("https://") { t = "http://" + t }
    while t.hasSuffix("/") { t.removeLast() }
    return t
}
