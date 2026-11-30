import Foundation
import XCTest
@testable import WordTailCore

final class MenuBarPopoverLayoutTests: XCTestCase {
    func testStandardDesktopPlacementCenteredBelowStatusButton() {
        let screenFrame = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let visibleFrame = NSRect(x: 0, y: 0, width: 1728, height: 1084)
        let buttonRect = NSRect(x: 1180, y: 1084, width: 32, height: 33)

        let frame = ScreenGeometry.menuBarPopoverFrame(
            panelSize: NSSize(width: 356, height: 540),
            anchorRectInScreen: buttonRect,
            fallbackPointerLocation: NSPoint(x: 1196, y: 1100),
            screenFrame: screenFrame,
            screenVisibleFrame: visibleFrame,
            menuBarThickness: 33
        )

        XCTAssertEqual(frame.width, 356, accuracy: 0.01)
        XCTAssertEqual(frame.height, 540, accuracy: 0.01)
        XCTAssertEqual(frame.maxY, 1084 - 6, accuracy: 0.01)
        XCTAssertEqual(frame.midX, buttonRect.midX, accuracy: 0.5)
    }

    func testRightEdgeClampingKeepsPanelInsideScreen() {
        let screenFrame = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let visibleFrame = NSRect(x: 0, y: 0, width: 1728, height: 1084)
        let buttonRect = NSRect(x: 1688, y: 1084, width: 28, height: 33)

        let frame = ScreenGeometry.menuBarPopoverFrame(
            panelSize: NSSize(width: 356, height: 520),
            anchorRectInScreen: buttonRect,
            fallbackPointerLocation: NSPoint(x: 1702, y: 1100),
            screenFrame: screenFrame,
            screenVisibleFrame: visibleFrame,
            menuBarThickness: 33
        )

        XCTAssertEqual(frame.maxX, screenFrame.maxX - 8, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(frame.minX, screenFrame.minX + 8)
        XCTAssertEqual(frame.maxY, 1078, accuracy: 0.01)
    }

    func testLeftEdgeClampingOnNarrowDisplay() {
        let screenFrame = NSRect(x: 0, y: 0, width: 800, height: 900)
        let visibleFrame = NSRect(x: 0, y: 0, width: 800, height: 876)
        let buttonRect = NSRect(x: 20, y: 876, width: 24, height: 24)

        let frame = ScreenGeometry.menuBarPopoverFrame(
            panelSize: NSSize(width: 356, height: 480),
            anchorRectInScreen: buttonRect,
            fallbackPointerLocation: NSPoint(x: 32, y: 888),
            screenFrame: screenFrame,
            screenVisibleFrame: visibleFrame,
            menuBarThickness: 24
        )

        XCTAssertEqual(frame.minX, screenFrame.minX + 8, accuracy: 0.01)
        XCTAssertLessThanOrEqual(frame.maxX, screenFrame.maxX - 8)
    }

    func testFullScreenVisibleNotchAndCollapsedAnchorFallbackPlacement() {
        let screenFrame = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        // In a Full-Screen Space with an auto-hidden menu bar, visibleFrame equals screenFrame.
        let fullScreenVisibleFrame = screenFrame

        // Case A: menu bar slid down in Full-Screen Space -> anchor rect is valid and on screen.
        let revealedButtonRect = NSRect(x: 1200, y: 1084, width: 32, height: 33)
        let revealedFrame = ScreenGeometry.menuBarPopoverFrame(
            panelSize: NSSize(width: 356, height: 540),
            anchorRectInScreen: revealedButtonRect,
            fallbackPointerLocation: NSPoint(x: 1216, y: 1100),
            screenFrame: screenFrame,
            screenVisibleFrame: fullScreenVisibleFrame,
            menuBarThickness: 33
        )
        XCTAssertEqual(revealedFrame.maxY, 1084 - 6, accuracy: 0.01)
        XCTAssertEqual(revealedFrame.midX, revealedButtonRect.midX, accuracy: 0.5)

        // Case B: status item window reported collapsed/nil/off-screen rect -> falls back to pointer X and menuBarThickness.
        let pointer = NSPoint(x: 1320, y: 1110)
        for badRect in [nil as NSRect?, NSRect.zero, NSRect(x: 1320, y: 1200, width: 30, height: 33)] {
            let fallbackFrame = ScreenGeometry.menuBarPopoverFrame(
                panelSize: NSSize(width: 356, height: 540),
                anchorRectInScreen: badRect,
                fallbackPointerLocation: pointer,
                screenFrame: screenFrame,
                screenVisibleFrame: fullScreenVisibleFrame,
                menuBarThickness: 33
            )
            XCTAssertEqual(fallbackFrame.maxY, 1117 - 33 - 6, accuracy: 0.01)
            XCTAssertEqual(fallbackFrame.midX, pointer.x, accuracy: 0.5)
        }
    }

    func testPartiallyRetractedFullScreenMenuBarClampsBelowMinimumBarHeight() {
        let screenFrame = NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let fullScreenVisibleFrame = screenFrame
        // Menu bar sliding out at top (minY = 1112 > 1117 - 12 = 1105)
        let retractingButtonRect = NSRect(x: 1200, y: 1112, width: 32, height: 33)

        let frame = ScreenGeometry.menuBarPopoverFrame(
            panelSize: NSSize(width: 356, height: 520),
            anchorRectInScreen: retractingButtonRect,
            fallbackPointerLocation: NSPoint(x: 1216, y: 1115),
            screenFrame: screenFrame,
            screenVisibleFrame: fullScreenVisibleFrame,
            menuBarThickness: 33
        )

        XCTAssertEqual(frame.maxY, screenFrame.maxY - 24 - 6, accuracy: 0.01)
    }

    func testSecondaryMonitorNegativeOriginCoordinates() {
        let secondaryFrame = NSRect(x: -1920, y: 0, width: 1920, height: 1080)
        let secondaryVisible = NSRect(x: -1920, y: 60, width: 1920, height: 996)
        let buttonRect = NSRect(x: -240, y: 1056, width: 28, height: 24)

        let frame = ScreenGeometry.menuBarPopoverFrame(
            panelSize: NSSize(width: 356, height: 500),
            anchorRectInScreen: buttonRect,
            fallbackPointerLocation: NSPoint(x: -226, y: 1068),
            screenFrame: secondaryFrame,
            screenVisibleFrame: secondaryVisible,
            menuBarThickness: 24
        )

        XCTAssertEqual(frame.midX, buttonRect.midX, accuracy: 0.5)
        XCTAssertEqual(frame.maxY, 1056 - 6, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(frame.minX, secondaryFrame.minX + 8)
        XCTAssertLessThanOrEqual(frame.maxX, secondaryFrame.maxX - 8)
        XCTAssertGreaterThanOrEqual(frame.minY, secondaryVisible.minY + 8)
    }

    func testShortDisplayHeightClampingViaMaxHeightAndFrame() {
        let shortFrame = NSRect(x: 0, y: 0, width: 1280, height: 480)
        let shortVisible = NSRect(x: 0, y: 60, width: 1280, height: 396)
        let buttonRect = NSRect(x: 900, y: 456, width: 28, height: 24)

        let maxH = ScreenGeometry.menuBarPopoverMaxHeight(
            anchorRectInScreen: buttonRect,
            screenFrame: shortFrame,
            screenVisibleFrame: shortVisible,
            menuBarThickness: 24
        )
        // anchorTopY = 456 - 6 = 450; bottomLimit = 60 + 8 = 68; available = 382
        XCTAssertEqual(maxH, 382, accuracy: 0.01)

        let frame = ScreenGeometry.menuBarPopoverFrame(
            panelSize: NSSize(width: 356, height: 640),
            anchorRectInScreen: buttonRect,
            fallbackPointerLocation: NSPoint(x: 914, y: 468),
            screenFrame: shortFrame,
            screenVisibleFrame: shortVisible,
            menuBarThickness: 24
        )

        XCTAssertEqual(frame.height, maxH, accuracy: 0.01)
        XCTAssertEqual(frame.maxY, 450, accuracy: 0.01)
        XCTAssertEqual(frame.minY, 68, accuracy: 0.01)
    }

    func testResizedPopoverPinsTopEdgeAndRespectsDockClearance() {
        let screenFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = NSRect(x: 0, y: 72, width: 1440, height: 800)
        let initialFrame = NSRect(x: 900, y: 366, width: 356, height: 500) // maxY = 866

        // Expand slightly -> top stays pinned at 866, bottom moves down.
        let expanded = ScreenGeometry.resizedMenuBarPopoverFrame(
            currentFrame: initialFrame,
            newSize: NSSize(width: 356, height: 560),
            screenFrame: screenFrame,
            screenVisibleFrame: visibleFrame
        )
        XCTAssertEqual(expanded.maxY, initialFrame.maxY, accuracy: 0.01)
        XCTAssertEqual(expanded.height, 560, accuracy: 0.01)
        XCTAssertEqual(expanded.minY, 306, accuracy: 0.01)

        // Contract back -> top stays pinned at 866.
        let contracted = ScreenGeometry.resizedMenuBarPopoverFrame(
            currentFrame: expanded,
            newSize: NSSize(width: 356, height: 500),
            screenFrame: screenFrame,
            screenVisibleFrame: visibleFrame
        )
        XCTAssertEqual(contracted.maxY, initialFrame.maxY, accuracy: 0.01)
        XCTAssertEqual(contracted.height, 500, accuracy: 0.01)

        // Excessively tall resize clamps above Dock (visibleFrame.minY + 8 = 80).
        let clamped = ScreenGeometry.resizedMenuBarPopoverFrame(
            currentFrame: initialFrame,
            newSize: NSSize(width: 356, height: 950),
            screenFrame: screenFrame,
            screenVisibleFrame: visibleFrame
        )
        XCTAssertEqual(clamped.maxY, initialFrame.maxY, accuracy: 0.01)
        XCTAssertEqual(clamped.minY, visibleFrame.minY + 8, accuracy: 0.01)
        XCTAssertEqual(clamped.height, 866 - 80, accuracy: 0.01)
    }
}
