import AppKit
import CoreGraphics
import XCTest

@testable import ChromeKeyboard

final class RecoveryTests: XCTestCase {
  private let chrome = Instance(pid: 101, seconds: 10, microseconds: 1)
  private let helper = Instance(pid: 201, seconds: 15, microseconds: 2)
  private let second = Instance(pid: 202, seconds: 16, microseconds: 3)
  private var requests: [Instance] = []
  private var polls = 0

  private var tap: CGEventTapInformation {
    var value = CGEventTapInformation()
    value.enabled = true
    value.eventTapID = 7
    value.tappingProcess = helper.pid
    value.processBeingTapped = chrome.pid
    value.eventsOfInterest = 0x1c00
    value.options = .defaultTap
    return value
  }

  private var attached: Snapshot {
    Snapshot(browsers: [chrome], helpers: [helper], taps: [tap])
  }

  private var clear: Snapshot {
    Snapshot(browsers: [chrome], helpers: [], taps: [])
  }

  // The last snapshot persists. Never send a real quit request in tests.
  private func simulate(_ frames: [Snapshot], recover: Bool = true) throws -> Outcome {
    var index = 0
    return try checkKeyboard(
      recover: recover,
      inspect: {
        defer { index += 1 }
        return frames[min(index, frames.count - 1)]
      },
      quit: { self.requests.append($0) },
      wait: { self.polls += 1 })
  }

  func testCheckOnly() throws {
    XCTAssertEqual(try simulate([attached], recover: false), .detected)
    XCTAssertEqual(requests, [])
    XCTAssertEqual(polls, 0)
  }

  func testNoBrowserAndNoMatch() throws {
    let missing = Snapshot(browsers: [], helpers: [helper], taps: [tap])
    XCTAssertEqual(try simulate([missing]), .noBrowser)
    XCTAssertEqual(try simulate([clear]), .clear)
    XCTAssertEqual(requests, [])
  }

  func testIgnoreUnrelatedRegistrations() throws {
    var taps = Array(repeating: tap, count: 7)
    taps[0].enabled = false
    taps[1].options = .listenOnly
    taps[2].processBeingTapped = 0
    taps[3].processBeingTapped = chrome.pid + 1
    taps[4].tappingProcess = second.pid
    taps[5].eventsOfInterest = 1
    taps[6].eventsOfInterest = .max
    let unrelated = Snapshot(browsers: [chrome], helpers: [helper], taps: taps)
    XCTAssertEqual(try simulate([unrelated]), .clear)
    XCTAssertEqual(requests, [])
  }

  func testMultipleOwnersFailClosed() {
    var other = tap
    other.tappingProcess = second.pid
    let both = Snapshot(browsers: [chrome], helpers: [helper, second], taps: [tap, other])
    XCTAssertThrowsError(try simulate([both])) { XCTAssertEqual($0 as? Failure, .ambiguous) }
    XCTAssertEqual(requests, [])
  }

  func testRejectStaleDiagnosisAndPIDReuse() {
    let reused = Instance(pid: helper.pid, seconds: helper.seconds, microseconds: 4)
    var changed = tap
    changed.eventTapID += 1
    let newOwner = Snapshot(browsers: [chrome], helpers: [reused], taps: [tap])
    let newFilter = Snapshot(browsers: [chrome], helpers: [helper], taps: [changed])
    for next in [clear, newOwner, newFilter] {
      XCTAssertThrowsError(try simulate([attached, next])) {
        XCTAssertEqual($0 as? Failure, .changed)
      }
    }
    XCTAssertEqual(requests, [])
  }

  func testQuitOnceAndWaitForStableRelease() throws {
    var another = tap
    another.eventTapID += 1
    let both = Snapshot(browsers: [chrome], helpers: [helper], taps: [tap, another])
    XCTAssertEqual(try simulate([both, both, attached, clear]), .released)
    XCTAssertEqual(requests, [helper])
    XCTAssertEqual(polls, 4)
  }

  func testChangingBrowserIsNotSuccess() {
    let replacement = Instance(pid: chrome.pid, seconds: 50, microseconds: 0)
    let restarted = Snapshot(browsers: [replacement], helpers: [], taps: [])
    XCTAssertThrowsError(try simulate([attached, attached, restarted])) {
      XCTAssertEqual($0 as? Failure, .browserChanged)
    }
    XCTAssertEqual(requests, [helper])
  }

  func testReattachmentIsNotSuccess() {
    var replacement = tap
    replacement.tappingProcess = second.pid
    let other = Snapshot(browsers: [chrome], helpers: [second], taps: [replacement])
    XCTAssertThrowsError(try simulate([attached, attached, clear, other])) {
      XCTAssertEqual($0 as? Failure, .stillAttached)
    }
    XCTAssertEqual(requests, [helper])
  }

  func testTimeoutNeverEscalates() {
    XCTAssertThrowsError(try simulate([attached])) {
      XCTAssertEqual($0 as? Failure, .stillAttached)
    }
    XCTAssertEqual(requests, [helper])
    XCTAssertEqual(polls, 20)
  }

  func testDeniedQuit() {
    XCTAssertThrowsError(
      try checkKeyboard(
        recover: true, inspect: { self.attached }, quit: { _ in throw Failure.denied },
        wait: { XCTFail("Unexpected poll") })
    ) { XCTAssertEqual($0 as? Failure, .denied) }
  }

  func testRejectUnrelatedRunningApplication() {
    XCTAssertThrowsError(try Product.helper.verify(.current)) {
      XCTAssertEqual($0 as? Failure, .identity)
    }
  }

  func testTapListCanGrowBetweenCalls() throws {
    let taps = try tapList { capacity, buffer, count in
      if let buffer {
        guard capacity >= 2 else { return .failure }
        buffer[0] = self.tap
        buffer[1] = self.tap
        buffer[1].eventTapID = 8
        count.pointee = 2
      } else {
        count.pointee = 1
      }
      return .success
    }
    XCTAssertEqual(taps.map(\.eventTapID), [7, 8])
  }

  func testInventoryFailureAndTruncation() {
    XCTAssertThrowsError(try tapList { _, _, _ in .failure })
    XCTAssertThrowsError(
      try tapList { _, _, count in
        count.pointee = .max
        return .success
      })
    XCTAssertThrowsError(
      try tapList { capacity, _, count in
        count.pointee = capacity
        return .success
      })
    XCTAssertThrowsError(
      try checkKeyboard(
        recover: true, inspect: { throw Failure.inventory },
        quit: { _ in XCTFail("Unexpected quit") }, wait: { XCTFail("Unexpected poll") })
    ) { XCTAssertEqual($0 as? Failure, .inventory) }
  }
}
