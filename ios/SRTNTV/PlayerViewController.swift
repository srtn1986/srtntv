// Tam ekran oynatici (VLCKit): TS, M3U8, MKV, MP4.
import AVFoundation
import UIKit
import VLCKit

final class PlayerViewController: UIViewController, VLCMediaPlayerDelegate, UIGestureRecognizerDelegate {
    private let item: PlayItem
    private var url: URL
    private let player = VLCMediaPlayer()
    private var started = false, closing = false, scrubbing = false, resumeOnActive = false
    private var fill = false
    private var hideTimer: Timer?, stallTimer: Timer?

    private let video = UIView()
    private let controls = UIView()
    private let center = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let titleLabel = UILabel()
    private let elapsed = UILabel(), total = UILabel()
    private let slider = UISlider()
    private var playButton: UIButton!, tracksButton: UIButton!, fillButton: UIButton!
    private let errorBox = UIStackView(), errorLabel = UILabel()
    private var failed: Bool {
        get { !errorBox.isHidden }
        set { errorBox.isHidden = !newValue; center.isHidden = newValue }
    }

    init(item: PlayItem) {
        self.item = item
        self.url = item.url
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    // MARK: yasam dongusu

    override func viewDidLoad() {
        super.viewDidLoad()
        buildUI()
        player.delegate = self
        player.drawable = video
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(background), name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(foreground), name: UIApplication.willEnterForegroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        start()
    }

    private func start() {
        failed = false
        spinner.startAnimating()
        guard let media = VLCMedia(url: url) else { return showError("Yayın adresi açılamadı.") }
        media.addOption(":network-caching=1500")
        media.addOption(":http-reconnect")
        player.media = media
        player.play()
        watchStall()
        showControls()
    }

    /// Hesap tek baglantili olabilir: kapatirken yayini mutlaka birak.
    @objc private func close() {
        guard !closing else { return }
        closing = true
        hideTimer?.invalidate(); stallTimer?.invalidate()
        player.delegate = nil
        player.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        dismiss(animated: true) {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    @objc private func background() {
        guard !failed else { return }
        if item.isLive { resumeOnActive = true; stallTimer?.invalidate(); player.stop() }
        else if player.isPlaying { resumeOnActive = true; player.pause() }
    }

    @objc private func foreground() {
        guard resumeOnActive, !closing else { return }
        resumeOnActive = false
        try? AVAudioSession.sharedInstance().setActive(true)
        item.isLive ? start() : player.play()
    }

    @objc private func interrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
        DispatchQueue.main.async { if self.player.isPlaying { self.player.pause() } }
    }

    // MARK: VLC

    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        DispatchQueue.main.async { self.stateChanged(newState) }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { self.timeChanged() }
    }

    nonisolated func mediaPlayerLengthChanged(_ length: Int64) {
        DispatchQueue.main.async { self.timeChanged() }
    }

    private func stateChanged(_ s: VLCMediaPlayerState) {
        guard !closing, !resumeOnActive else { return }
        switch s {
        case .opening: spinner.startAnimating()
        case .playing: refreshTracks()
        case .error: showError(item.isLive ? "Yayın açılamadı. Kanal kapalı ya da hesap başka bir cihazda kullanılıyor olabilir." : "Video açılamadı.")
        case .stopped:
            // film bitti -> kapat; canli yayin kendiliginden durduysa haber ver
            if !failed { item.isLive ? showError("Yayın kesildi.") : close() }
        default: break
        }
        refreshPlayButton()
    }

    private func timeChanged() {
        guard !closing else { return }
        spinner.stopAnimating()
        failed = false
        watchStall()
        guard !item.isLive, !scrubbing else { return }
        let len = player.media?.length.intValue ?? 0, now = player.time.intValue
        slider.isEnabled = len > 0
        slider.value = len > 0 ? Float(now) / Float(len) : 0
        elapsed.text = Self.clock(now)
        total.text = len > 0 ? Self.clock(len) : ""
    }

    /// 20 sn boyunca hic ilerleme yoksa kullaniciyi bekletme.
    private func watchStall() {
        stallTimer?.invalidate()
        stallTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.closing, self.player.state != .paused else { return }
                self.showError("Yayından veri gelmiyor.")
            }
        }
    }

    private func showError(_ text: String) {
        stallTimer?.invalidate()
        spinner.stopAnimating()
        errorLabel.text = text
        failed = true
        showControls()
    }

    private static func clock(_ ms: Int32) -> String {
        let s = max(0, Int(ms) / 1000)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: eylemler

    @objc private func togglePlay() {
        if player.isPlaying { stallTimer?.invalidate(); player.pause() } else { player.play(); watchStall() }
        refreshPlayButton()
        showControls()
    }

    private func skip(_ seconds: Int32) {
        let len = player.media?.length.intValue ?? 0
        let t = max(0, player.time.intValue + seconds * 1000)
        player.time = VLCTime(int: len > 0 ? min(t, max(0, len - 1000)) : t)
        showControls()
    }

    @objc private func scrubStart() { scrubbing = true; hideTimer?.invalidate() }
    @objc private func scrubMove() {
        elapsed.text = Self.clock(Int32(slider.value * Float(player.media?.length.intValue ?? 0)))
    }
    @objc private func scrubEnd() {
        player.position = Double(slider.value)
        scrubbing = false
        showControls()
    }

    private func toggleFill() {
        fill.toggle()
        player.videoFitMode = fill ? .larger : .smaller
        fillButton.setImage(Self.icon(fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", 18), for: .normal)
        showControls()
    }

    /// Diger bicimle dene: TS acilmiyorsa M3U8, M3U8 acilmiyorsa TS.
    private func retry(alternate: Bool) {
        if alternate, let alt = item.altURL { url = url == item.url ? alt : item.url }
        player.stop()
        // VLC durdurmayi arka planda bitirir; tek baglantili hesapta eskisi kapanmadan yenisini acma
        failed = false
        spinner.startAnimating()
        resumeOnActive = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, !self.closing else { return }
            self.resumeOnActive = false
            self.start()
        }
    }

    private func refreshPlayButton() {
        playButton.setImage(Self.icon(player.isPlaying ? "pause.fill" : "play.fill", 34), for: .normal)
        playButton.accessibilityLabel = player.isPlaying ? "Duraklat" : "Oynat"
    }

    private func refreshTracks() {
        tracksButton.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            guard let self else { return done([]) }
            let audio = self.player.audioTracks.map { t in
                UIAction(title: t.trackName, state: t.isSelected ? .on : .off) { _ in t.isSelectedExclusively = true }
            }
            let subs = self.player.textTracks
            var text = subs.map { t in
                UIAction(title: t.trackName, state: t.isSelected ? .on : .off) { _ in t.isSelectedExclusively = true }
            }
            if !text.isEmpty {
                text.insert(UIAction(title: "Kapalı", state: subs.contains { $0.isSelected } ? .off : .on) { [weak self] _ in
                    self?.player.deselectAllTextTracks()
                }, at: 0)
            }
            var out: [UIMenuElement] = []
            if !audio.isEmpty { out.append(UIMenu(title: "Ses", options: .displayInline, children: audio)) }
            if !text.isEmpty { out.append(UIMenu(title: "Altyazı", options: .displayInline, children: text)) }
            if out.isEmpty { out.append(UIAction(title: "Seçenek yok", attributes: .disabled) { _ in }) }
            done(out)
        }])
    }

    // MARK: kontroller

    @objc private func tapped() { controls.alpha > 0.5 ? hideControls() : showControls() }

    private func showControls() {
        UIView.animate(withDuration: 0.2) { self.controls.alpha = 1 }
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.failed, self.player.isPlaying, !UIAccessibility.isVoiceOverRunning else { return }
                self.hideControls()
            }
        }
    }

    private func hideControls() {
        hideTimer?.invalidate()
        UIView.animate(withDuration: 0.25) { self.controls.alpha = 0 }
    }

    // Dugmelere dokunmak kontrolleri gizlemesin
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is UIControl)
    }

    // MARK: gorunum

    private static func icon(_ name: String, _ size: CGFloat) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .semibold))
    }

    private func button(_ name: String, _ size: CGFloat, _ label: String, _ action: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system, primaryAction: UIAction { _ in action() })
        b.setImage(Self.icon(name, size), for: .normal)
        b.tintColor = .white
        b.accessibilityLabel = label
        b.setContentHuggingPriority(.required, for: .horizontal)
        b.widthAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        b.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        return b
    }

    private func pill(_ title: String, primary: Bool, _ action: @escaping () -> Void) -> UIButton {
        var c = primary ? UIButton.Configuration.filled() : .gray()
        c.title = title
        c.cornerStyle = .capsule
        c.baseBackgroundColor = primary ? .accent : UIColor(white: 1, alpha: 0.16)
        c.baseForegroundColor = primary ? .black : .white
        return UIButton(configuration: c, primaryAction: UIAction { _ in action() })
    }

    private func buildUI() {
        view.backgroundColor = .black
        for v in [video, controls] {
            v.frame = view.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(v)
        }
        video.isUserInteractionEnabled = false
        controls.backgroundColor = UIColor(white: 0, alpha: 0.45)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        view.addGestureRecognizer(tap)

        titleLabel.text = item.title
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        tracksButton = button("captions.bubble", 18, "Ses ve altyazı") {}
        tracksButton.showsMenuAsPrimaryAction = true
        fillButton = button("arrow.up.left.and.arrow.down.right", 18, "Ekranı doldur") { [weak self] in self?.toggleFill() }
        let top = UIStackView(arrangedSubviews: [button("xmark", 19, "Kapat") { [weak self] in self?.close() },
                                                 titleLabel, tracksButton, fillButton])
        top.spacing = 8
        top.alignment = .center

        playButton = button("pause.fill", 34, "Duraklat") { [weak self] in self?.togglePlay() }
        center.addArrangedSubview(playButton)
        center.spacing = 56
        if !item.isLive {
            center.insertArrangedSubview(button("gobackward.10", 27, "10 saniye geri") { [weak self] in self?.skip(-10) }, at: 0)
            center.addArrangedSubview(button("goforward.10", 27, "10 saniye ileri") { [weak self] in self?.skip(10) })
        }

        let bottom = UIStackView()
        bottom.spacing = 12
        bottom.alignment = .center
        if item.isLive {
            let badge = UILabel()
            badge.text = "  ● CANLI  "
            badge.font = .systemFont(ofSize: 11, weight: .heavy)
            badge.textColor = .white
            badge.backgroundColor = .live
            badge.layer.cornerRadius = 6
            badge.clipsToBounds = true
            badge.heightAnchor.constraint(equalToConstant: 24).isActive = true
            bottom.addArrangedSubview(badge)
            bottom.addArrangedSubview(UIView())
        } else {
            for l in [elapsed, total] {
                l.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
                l.textColor = .white
                l.setContentHuggingPriority(.required, for: .horizontal)
                l.setContentCompressionResistancePriority(.required, for: .horizontal)
            }
            elapsed.text = "0:00"
            slider.isEnabled = false
            slider.minimumTrackTintColor = .accent
            slider.accessibilityLabel = "Konum"
            slider.addTarget(self, action: #selector(scrubStart), for: .touchDown)
            slider.addTarget(self, action: #selector(scrubMove), for: .valueChanged)
            slider.addTarget(self, action: #selector(scrubEnd), for: [.touchUpInside, .touchUpOutside, .touchCancel])
            [elapsed, slider, total].forEach(bottom.addArrangedSubview)
        }

        errorLabel.textColor = .white
        errorLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center
        let actions = UIStackView(arrangedSubviews: [pill("Tekrar dene", primary: true) { [weak self] in self?.retry(alternate: false) }])
        actions.spacing = 10
        if item.altURL != nil {
            actions.addArrangedSubview(pill("Diğer biçimle dene", primary: false) { [weak self] in self?.retry(alternate: true) })
        }
        errorBox.axis = .vertical
        errorBox.alignment = .center
        errorBox.spacing = 16
        failed = false
        errorBox.backgroundColor = UIColor(white: 0.08, alpha: 0.95)
        errorBox.layer.cornerRadius = 20
        errorBox.isLayoutMarginsRelativeArrangement = true
        errorBox.directionalLayoutMargins = .init(top: 20, leading: 24, bottom: 20, trailing: 24)
        [errorLabel, actions].forEach(errorBox.addArrangedSubview)

        spinner.color = .accent
        [top, center, bottom].forEach(controls.addSubview)
        [spinner, errorBox].forEach(view.addSubview)
        [top, center, bottom, spinner, errorBox].forEach { $0.translatesAutoresizingMaskIntoConstraints = false }
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: g.topAnchor, constant: 10),
            top.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 8),
            top.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -8),
            center.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            center.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            bottom.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 16),
            bottom.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -16),
            bottom.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -10),
            bottom.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 64),
            errorBox.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            errorBox.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorBox.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
            errorBox.widthAnchor.constraint(lessThanOrEqualTo: g.widthAnchor, constant: -32),
        ])
        refreshTracks()
    }
}
