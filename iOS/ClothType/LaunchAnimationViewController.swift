import AVFoundation
import UIKit

final class LaunchAnimationViewController: UIViewController {
    private let player: AVPlayer
    private let playerLayer: AVPlayerLayer
    private var onFinish: (() -> Void)?
    private var playbackObservers: [NSObjectProtocol] = []
    private var playbackTimeout: Task<Void, Never>?

    init(videoURL: URL, onFinish: @escaping () -> Void) {
        let player = AVPlayer(url: videoURL)
        self.player = player
        self.playerLayer = AVPlayerLayer(player: player)
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(videoURL:onFinish:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(named: "LaunchBackground")
        let poster = UIImageView(image: UIImage(named: "LaunchPoster"))
        poster.contentMode = .scaleAspectFit
        poster.frame = view.bounds
        poster.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(poster)
        playerLayer.videoGravity = .resizeAspect
        view.layer.addSublayer(playerLayer)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard playbackTimeout == nil, onFinish != nil else { return }
        guard let item = player.currentItem else {
            finish()
            return
        }

        let notifications: [Notification.Name] = [
            AVPlayerItem.didPlayToEndTimeNotification,
            AVPlayerItem.failedToPlayToEndTimeNotification
        ]
        playbackObservers = notifications.map { name in
            NotificationCenter.default.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.finish() }
            }
        }

        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        player.playImmediately(atRate: 1)

        // A stalled local player must still let the user reach the main interface.
        playbackTimeout = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(5))
            } catch {
                return
            }
            self?.finish()
        }
    }

    func finish() {
        guard let onFinish else { return }
        self.onFinish = nil
        playbackTimeout?.cancel()
        playbackObservers.forEach { NotificationCenter.default.removeObserver($0) }
        playbackObservers.removeAll()
        player.pause()
        onFinish()
    }

    deinit {
        playbackTimeout?.cancel()
        playbackObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }
}
