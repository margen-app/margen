import UIKit
import XCTest
@testable import Margen

@MainActor
final class CraftedExperienceTests: XCTestCase {
    func testCompactBrandUsesBundledArtWithoutBecomingAnAccessibilityStop() throws {
        let mark = UIImageView()
        MargenTheme.TabContent.styleMark(mark)
        let compact = try XCTUnwrap(UIImage(named: "MargiCompact"))
        XCTAssertEqual(mark.image?.pngData(), compact.pngData())
        XCTAssertEqual(mark.contentMode, .scaleAspectFit)
        XCTAssertFalse(mark.isAccessibilityElement)
        XCTAssertTrue(mark.accessibilityElementsHidden)
    }

    func testSignatureTemplateShapesStayDistinctAtThreeOpticalSizes() throws {
        for size in [20, 24, 28] as [CGFloat] {
            var symbols = Set<Data>()
            for tab in AppTab.allCases {
                for selected in [false, true] {
                    let image = MargenSignature.image(for: tab, selected: selected, size: size)
                    XCTAssertEqual(image.size, CGSize(width: size, height: size))
                    XCTAssertEqual(image.renderingMode, .alwaysTemplate)
                    XCTAssertTrue(symbols.insert(try XCTUnwrap(image.pngData())).inserted)
                }
                let item = tab.makeTabBarItem()
                XCTAssertEqual(item.title, tab.title)
                XCTAssertEqual(item.tag, tab.index)
                XCTAssertNotEqual(item.image?.pngData(), item.selectedImage?.pngData())
            }
        }
    }

    func testFiveBundledAPNGsHaveBoundedIndependentFramesAndOriginalCadence() async throws {
        let expected: [MargiGesture: Int] = [
            .greeting: 40, .pageTurn: 46, .streak: 44, .thinking: 43, .listening: 39,
        ]
        for gesture in MargiGesture.allCases {
            let frames = MargiFrameSource(url: try XCTUnwrap(gesture.resourceURL))
            let count = await frames.count()
            XCTAssertEqual(count, expected[gesture])
            for index in [0, count / 2, count - 1] {
                let decoded = await frames.frame(at: index)
                let frame = try XCTUnwrap(decoded, "\(gesture) frame \(index)")
                XCTAssertEqual(frame.image.width, 384)
                XCTAssertEqual(frame.image.height, 384)
                XCTAssertEqual(frame.duration, 0.04, accuracy: 0.001)
            }
        }
    }

    func testGestureRequiresAWindowAndStopsWhenMotionIsReduced() {
        let margi = MargiView(context: .reading)
        let player = MargiGesturePlayer(owner: margi, allowsMotion: { _ in true })
        player.play(.greeting, reduceMotion: false)
        XCTAssertNil(player.gesture)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 650))
        window.addSubview(margi)
        player.play(.greeting, reduceMotion: true)
        XCTAssertNil(player.gesture)
        player.play(.greeting, reduceMotion: false)
        XCTAssertEqual(player.gesture, .greeting)
        player.stop()
        XCTAssertNil(player.gesture)
        XCTAssertEqual(margi.image?.pngData(), UIImage(named: "MargiPresentation")?.pngData())
    }

    func testBackgroundNotificationCancelsPlaybackAndRestoresThePose() async {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 650))
        let margi = MargiView(context: .hint)
        window.addSubview(margi)
        let player = MargiGesturePlayer(owner: margi, allowsMotion: { _ in true })
        player.play(.thinking, reduceMotion: false)
        XCTAssertEqual(player.gesture, .thinking)
        NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(1)
        while player.gesture != nil && clock.now < deadline {
            try? await clock.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(player.gesture)
        XCTAssertEqual(margi.image?.pngData(), UIImage(named: "MargiThinking")?.pngData())
    }

    func testObsidianNavigationAndReadingPaperAreIndependent() throws {
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let light = UITraitCollection(userInterfaceStyle: .light)
        var settings = ReaderSettings()
        settings.theme = .sepia
        let paper = try XCTUnwrap(settings.backgroundOverride)
        XCTAssertTrue(paper.resolvedColor(with: light).isEqual(paper.resolvedColor(with: dark)))
        XCTAssertFalse(paper.isEqual(MargenTheme.Companion.canvas.resolvedColor(with: dark)))
        var red: CGFloat = 1
        var green: CGFloat = 1
        var blue: CGFloat = 1
        XCTAssertTrue(MargenTheme.Companion.canvas.resolvedColor(with: dark)
            .getRed(&red, green: &green, blue: &blue, alpha: nil))
        XCTAssertEqual([red, green, blue], [0, 0, 0])
    }
}
