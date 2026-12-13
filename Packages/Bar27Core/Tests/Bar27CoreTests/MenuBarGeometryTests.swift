import CoreGraphics
import Testing
@testable import Bar27Core

private typealias Screen = MenuBarGeometry.Screen

/// Built-in screen with a 37 pt menu bar, external screen to its right, 200 pt higher.
private let builtIn = Screen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 60, width: 1512, height: 885))
private let externalWithBar = Screen(frame: CGRect(x: 1512, y: 200, width: 2560, height: 1440), visibleFrame: CGRect(x: 1512, y: 200, width: 2560, height: 1415))
private let externalWithoutBar = Screen(frame: externalWithBar.frame, visibleFrame: externalWithBar.frame)

@Test func pointerInTheBarOfASingleScreen() {
    #expect(MenuBarGeometry.isInMenuBar(CGPoint(x: 700, y: 960), screens: [builtIn]))
    #expect(MenuBarGeometry.isInMenuBar(CGPoint(x: 700, y: 945), screens: [builtIn]))
    #expect(!MenuBarGeometry.isInMenuBar(CGPoint(x: 700, y: 944), screens: [builtIn]))
    #expect(!MenuBarGeometry.isInMenuBar(CGPoint(x: 700, y: 30), screens: [builtIn]))
}

@Test func pointerPushedAgainstTheTopEdgeCounts() {
    #expect(MenuBarGeometry.isInMenuBar(CGPoint(x: 700, y: 982), screens: [builtIn]))
}

@Test func eachScreenIsTestedWithItsOwnBar() {
    let screens = [builtIn, externalWithBar]
    // Height 1630 is in the bar of the external screen, far above the built-in one.
    #expect(MenuBarGeometry.isInMenuBar(CGPoint(x: 2000, y: 1630), screens: screens))
    // Height 960 is in the built-in bar, but in the middle of the external screen.
    #expect(MenuBarGeometry.isInMenuBar(CGPoint(x: 700, y: 960), screens: screens))
    #expect(!MenuBarGeometry.isInMenuBar(CGPoint(x: 2000, y: 960), screens: screens))
}

@Test func screenWithoutMenuBarNeverMatches() {
    let screens = [builtIn, externalWithoutBar]
    #expect(!MenuBarGeometry.isInMenuBar(CGPoint(x: 2000, y: 1639), screens: screens))
    #expect(!MenuBarGeometry.isInMenuBar(CGPoint(x: 2000, y: 1640), screens: screens))
    #expect(MenuBarGeometry.isInMenuBar(CGPoint(x: 700, y: 960), screens: screens))
}

@Test func pointerOutsideEveryScreen() {
    #expect(!MenuBarGeometry.isInMenuBar(CGPoint(x: -50, y: 960), screens: [builtIn]))
    #expect(!MenuBarGeometry.isInMenuBar(CGPoint(x: 700, y: 960), screens: []))
}
