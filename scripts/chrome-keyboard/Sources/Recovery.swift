import CoreGraphics
import Foundation

// A PID alone can be reused between the diagnosis and the quit request.
struct Instance: Hashable {
  let pid: pid_t
  let seconds: UInt64
  let microseconds: UInt64
}

struct Binding: Hashable {
  let tapID: UInt32
  let owner: Instance
  let browser: Instance
}

struct Snapshot {
  let browsers: Set<Instance>
  let bindings: Set<Binding>

  init(browsers: Set<Instance>, helpers: Set<Instance>, taps: [CGEventTapInformation]) {
    self.browsers = browsers
    // Match the exact key-down, key-up and modifier filter in openai/codex#49697.
    // processBeingTapped is zero for a session-wide tap.
    bindings = Set(
      taps.compactMap { tap in
        guard tap.enabled, tap.options == .defaultTap, tap.eventsOfInterest == 0x1c00,
          tap.processBeingTapped > 0, tap.tappingProcess > 0,
          let owner = helpers.first(where: { $0.pid == tap.tappingProcess }),
          let browser = browsers.first(where: { $0.pid == tap.processBeingTapped })
        else { return nil }
        return Binding(tapID: tap.eventTapID, owner: owner, browser: browser)
      })
  }
}

enum Outcome: String {
  case noBrowser = "No Google Chrome process found."
  case clear = "No matching Computer Use keyboard filter on Chrome."
  case detected = """
    Computer Use has a keyboard filter on Chrome. It may be in active use.
    If typing doubles, finish all Computer Use tasks before running --recover.
    Recovery asks the shared helper to quit for all apps.
    """
  case released = "Filter cleared. Check physical typing in Chrome's address bar and a text field."
}

enum Failure: String, Error {
  case inventory = "Could not get a complete event tap list."
  case identity = "Could not verify the running application and its owner."
  case ambiguous = "Multiple helpers match. No quit request sent."
  case changed = "The keyboard filter or process changed. Check again."
  case denied = "macOS declined the helper quit request."
  case browserChanged = "Chrome changed during recovery. Unable to confirm recovery."
  case stillAttached = "A matching filter persisted or returned. No further quit requests sent."
}

func checkKeyboard(
  recover: Bool,
  inspect: () throws -> Snapshot,
  quit: (Instance) throws -> Void,
  wait: () -> Void
) throws -> Outcome {
  let first = try inspect()
  guard !first.browsers.isEmpty else { return .noBrowser }
  guard let match = first.bindings.first else { return .clear }
  guard recover else { return .detected }
  guard first.bindings.allSatisfy({ $0.owner == match.owner }) else { throw Failure.ambiguous }
  guard try inspect().bindings == first.bindings else { throw Failure.changed }
  try quit(match.owner)

  // A successful quit request is asynchronous. Check for a replacement helper too.
  let targets = Set(first.bindings.map(\.browser))
  var clearSamples = 0
  for _ in 0..<20 {
    wait()
    let after = try inspect()
    guard targets.isSubset(of: after.browsers) else { throw Failure.browserChanged }
    if !after.bindings.isEmpty {
      guard clearSamples == 0, after.bindings.isSubset(of: first.bindings) else {
        throw Failure.stillAttached
      }
    }
    clearSamples = after.bindings.isEmpty ? clearSamples + 1 : 0
    if clearSamples == 3 { return .released }
  }
  throw Failure.stillAttached
}
