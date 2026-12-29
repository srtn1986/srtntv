// Arka ucu Mac'te gercek sunucuya karsi dener (Xcode gerekmez):
//   swiftc ios/SRTNTV/Backend.swift ios/SRTNTV/ConfigStore.swift ios/tests/main.swift -o /tmp/srtn-test
//   /tmp/srtn-test "<config.json yolu>"
// Giris bilgilerini ekrana yazmaz.
import Foundation

final class MemoryStore: ConfigStore, @unchecked Sendable {
    var cfg: [String: Any] = [:]
    func load() -> [String: Any] { cfg }
    func save(_ c: [String: Any]) { cfg = c }
}
final class Box: @unchecked Sendable { var items: [PlayItem] = [] }

func parse(_ s: String) -> Any { try! JSONSerialization.jsonObject(with: Data(s.utf8), options: .fragmentsAllowed) }
func dict(_ s: String) -> [String: Any] { parse(s) as? [String: Any] ?? [:] }
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "GECTI " : "KALDI ", what); if !ok { failures += 1 } }

let src = dict(String(decoding: try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])), as: UTF8.self))
let store = MemoryStore(), box = Box()
let b = Backend(store: store, onPlay: { box.items.append($0) })

// Sunucular hatali girislerde IP'yi engelleyebilir; bu adim yalnizca istenirse calisir
if CommandLine.arguments.contains("--hatali-giris") {
    let bad = dict(try await b.call("connect", [str(src["server"]), "yok-boyle-biri", "x", true]))
    check(bad["ok"] as? Bool == false && store.cfg.isEmpty, "yanlis giris reddedilir, kaydedilmez")
}
let c = dict(try await b.call("connect", [str(src["server"]), str(src["username"]), str(src["password"]), true]))
check(c["ok"] as? Bool == true, "giris"); print("   hesap:", c["account"] ?? c)
if c["ok"] as? Bool != true { exit(1) }

var first: [String: [Any]] = [:]
for m in ["live", "vod", "series"] {
    let t = Date(); let d = dict(try await b.call("load", [m]))
    let items = d["items"] as? [[Any]] ?? []; first[m] = items.first
    check(!items.isEmpty, "\(m): \((d["cats"] as? [Any])?.count ?? 0) kategori, \(items.count) oge, \(String(format: "%.1f", -t.timeIntervalSinceNow)) sn")
}
let v = dict(try await b.call("vod_info", [first["vod"]![0]]))
check(v["ok"] as? Bool == true, "film bilgisi")
let s = dict(try await b.call("series_info", [first["series"]![0]]))
let seasons = s["seasons"] as? [[String: Any]] ?? []
check(!seasons.isEmpty, "dizi: \(seasons.count) sezon")
_ = try await b.call("short_epg", [first["live"]![0]])

_ = try await b.call("play", ["live", first["live"]![0], "ts"])
_ = try await b.call("play", ["vod", first["vod"]![0], NSNull()])
check(box.items.count == 2 && box.items[0].url.pathExtension == "ts" && box.items[0].altURL?.pathExtension == "m3u8"
      && !box.items[1].isLive, "oynatma adresleri")
check((parse(try await b.call("get_recent", [])) as? [Any])?.count == 2, "son izlenenler")
let on = dict(try await b.call("toggle_favorite", ["live", "1"])), off = dict(try await b.call("toggle_favorite", ["live", "1"]))
check(on["on"] as? Bool == true && off["on"] as? Bool == false, "favori ekle/cikar")
_ = try await b.call("logout", []); check(str(store.cfg["password"]).isEmpty, "cikista sifre silinir")
print(failures == 0 ? "HEPSI GECTI" : "\(failures) HATA"); exit(failures == 0 ? 0 : 1)
