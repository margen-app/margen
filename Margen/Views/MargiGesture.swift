import ImageIO
import UIKit

/// Each derivative contains the contributed frames at a bounded size with the
/// master's order and cadence. Resources are loose PNGs, not UIImage assets.
enum MargiGesture: String, CaseIterable {
    case greeting = "margi-saludo"
    case pageTurn = "margi-hojeando"
    case streak = "margi-celebracion-racha"
    case thinking = "margi-pensando"
    case listening = "margi-escuchando"

    var resourceURL: URL? {
        Bundle(for: MargiView.self).url(forResource: rawValue, withExtension: "png", subdirectory: "MargiGestures")
    }
}

/// The actor confines the source and decode work to its own executor. Only the
/// displayed frame and the next decoded frame are handed to UIKit.
actor MargiFrameSource {
    struct Frame: @unchecked Sendable {
        // CGImage is immutable. UIKit presentation owns a distinct UIImage.
        let image: CGImage
        let duration: TimeInterval
    }

    private let url: URL
    private var source: CGImageSource?

    init(url: URL) {
        self.url = url
    }

    func count() -> Int {
        guard !Task.isCancelled else { return 0 }
        return loadSource().map { CGImageSourceGetCount($0) } ?? 0
    }

    func frame(at index: Int) -> Frame? {
        guard !Task.isCancelled, let source = loadSource(),
              index >= 0, index < CGImageSourceGetCount(source) else { return nil }
        let options = [
            kCGImageSourceShouldCache: true,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary
        guard let image = CGImageSourceCreateImageAtIndex(source, index, options) else { return nil }
        let metadata = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]
        let png = metadata?[kCGImagePropertyPNGDictionary as String] as? [String: Any]
        let frameDelay = png?[kCGImagePropertyAPNGUnclampedDelayTime as String] as? NSNumber
            ?? png?[kCGImagePropertyAPNGDelayTime as String] as? NSNumber
        // The five delivered sequences use 25 fps; fall back to that cadence
        // on runtimes that omit the APNG per-frame delay properties.
        let seconds = frameDelay?.doubleValue ?? 0.04
        if !Task.isCancelled {
            CGImageSourceRemoveCacheAtIndex(source, index)
        }
        guard !Task.isCancelled else { return nil }
        return Frame(image: image, duration: seconds.isFinite && (0.01...2).contains(seconds) ? seconds : 0.04)
    }

    private func loadSource() -> CGImageSource? {
        if source == nil {
            source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        }
        return source
    }
}

@MainActor
final class MargiGesturePlayer {
    private weak var owner: MargiView?
    private weak var playbackWindow: UIWindow?
    private let allowsMotion: @MainActor (UIView) -> Bool
    private var task: Task<Void, Never>?
    private var notifications: [NSObjectProtocol] = []
    private var playbackID: UUID?
    private(set) var gesture: MargiGesture?
    private static var activePlayers = NSMapTable<UIWindow, MargiGesturePlayer>(
        keyOptions: .weakMemory, valueOptions: .weakMemory
    )

    init(owner: MargiView, allowsMotion: @escaping @MainActor (UIView) -> Bool = {
        MargenMotion.permitsAnimation(in: $0)
    }) {
        self.owner = owner
        self.allowsMotion = allowsMotion
    }

    deinit {
        task?.cancel()
        notifications.forEach { NotificationCenter.default.removeObserver($0) }
    }

    func play(_ gesture: MargiGesture, reduceMotion: Bool? = nil) {
        guard !(reduceMotion ?? UIAccessibility.isReduceMotionEnabled), self.gesture != gesture, let owner,
              let window = owner.window, allowsMotion(owner),
              let url = gesture.resourceURL else { return }
        Self.activePlayers.object(forKey: window)?.stop()
        stop()

        Self.activePlayers.setObject(self, forKey: window)
        playbackWindow = window
        self.gesture = gesture
        let playbackID = UUID()
        self.playbackID = playbackID
        let center = NotificationCenter.default
        notifications = [
            center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.stop() }
            },
            center.addObserver(forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    if UIAccessibility.isReduceMotionEnabled { self?.stop() }
                }
            },
        ]
        if let scene = window.windowScene {
            notifications.append(center.addObserver(
                forName: UIScene.willDeactivateNotification, object: scene, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.stop() }
            })
        }

        let frames = MargiFrameSource(url: url)
        task = Task { [weak self, weak owner] in
            let count = await frames.count()
            let clock = ContinuousClock()
            var deadline = clock.now
            for index in 0..<count {
                guard !Task.isCancelled, let frame = await frames.frame(at: index),
                      !Task.isCancelled, let owner, self?.allowsMotion(owner) == true,
                      self?.playbackID == playbackID else { break }
                if index == 0 { deadline = clock.now }
                deadline = deadline.advanced(by: .seconds(frame.duration))
                if deadline > clock.now {
                    // Both endpoints of the supplied sequences are transparent.
                    // Keep the pose visible at those endpoints.
                    if index > 0 && index < count - 1 { owner.showGestureFrame(frame.image) }
                    if index == count - 1 { owner.showGestureFrame(nil) }
                    try? await clock.sleep(until: deadline)
                }
            }
            if self?.playbackID == playbackID { self?.stop() }
        }
    }

    func stop() {
        let wasPlaying = gesture != nil
        playbackID = nil
        task?.cancel()
        task = nil
        gesture = nil
        notifications.forEach { NotificationCenter.default.removeObserver($0) }
        notifications.removeAll()
        if let window = playbackWindow, Self.activePlayers.object(forKey: window) === self {
            Self.activePlayers.removeObject(forKey: window)
        }
        playbackWindow = nil
        if wasPlaying { owner?.showGestureFrame(nil) }
    }
}
