import Testing
import UIKit
@testable import DiaryOneInternal
@MainActor struct APP119KeyboardTests {
    @Test func onlyBottomOcclusionSuppressesNavigation() {
        let window = CGRect(x: 0, y: 0, width: 393, height: 852)
        #expect(D1KeyboardVisibilityObserver.ObserverView.occludesBottom(keyboard: CGRect(x: 0, y: 550, width: 393, height: 302), window: window))
        #expect(D1KeyboardVisibilityObserver.ObserverView.occludesBottom(keyboard: CGRect(x: 0, y: 808, width: 393, height: 44), window: window))
        #expect(!D1KeyboardVisibilityObserver.ObserverView.occludesBottom(keyboard: CGRect(x: 0, y: 852, width: 393, height: 302), window: window))
        #expect(!D1KeyboardVisibilityObserver.ObserverView.occludesBottom(keyboard: CGRect(x: 0, y: 400, width: 393, height: 200), window: window))
        #expect(!D1KeyboardVisibilityObserver.ObserverView.occludesBottom(keyboard: .zero, window: window))
    }
}
