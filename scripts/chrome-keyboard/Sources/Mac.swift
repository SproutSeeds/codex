import AppKit
import CoreGraphics
import Security

enum Product: String {
  case chrome = "com.google.Chrome"
  case helper = "com.openai.sky.CUAService"

  // Check the running code. Names and bundle IDs by themselves are spoofable.
  func verify(_ app: NSRunningApplication) throws -> Instance {
    let pid = app.processIdentifier
    let instance = try ownedInstance(pid)
    let team = self == .chrome ? "EQHXZ8M8AV" : "2DC432GLL2"
    let rule = """
      anchor apple generic and identifier "\(rawValue)" and certificate leaf[subject.OU] = "\(team)"
      """
    let attributes = [kSecGuestAttributePid as String: pid] as CFDictionary
    var code: SecCode?
    var requirement: SecRequirement?
    guard app.bundleIdentifier == rawValue,
      SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
      let requirement,
      SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
      SecCodeCheckValidity(code, [], requirement) == errSecSuccess,
      try ownedInstance(pid) == instance
    else { throw Failure.identity }
    return instance
  }
}

private func ownedInstance(_ pid: pid_t) throws -> Instance {
  var info = proc_bsdinfo()
  let size = Int32(MemoryLayout.size(ofValue: info))
  guard pid > 0, getuid() != 0, getuid() == geteuid(),
    proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
    info.pbi_uid == getuid(), info.pbi_ruid == getuid(), info.pbi_start_tvsec != 0
  else { throw Failure.identity }
  return Instance(pid: pid, seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec)
}

typealias ReadTaps = (
  UInt32, UnsafeMutablePointer<CGEventTapInformation>?, UnsafeMutablePointer<UInt32>
) -> CGError

// CoreGraphics returns metadata about installed taps. Never subscribe to any input.
func tapList(read: ReadTaps = CGGetEventTapList) throws -> [CGEventTapInformation] {
  var count: UInt32 = 0
  guard read(0, nil, &count) == .success else { throw Failure.inventory }
  // Leave room for taps created between calls. A full buffer might be truncated.
  let (capacity, overflow) = count.addingReportingOverflow(16)
  guard !overflow else { throw Failure.inventory }
  var taps = [CGEventTapInformation](repeating: .init(), count: Int(capacity))
  let status = taps.withUnsafeMutableBufferPointer { read(capacity, $0.baseAddress, &count) }
  guard status == .success, count < capacity else { throw Failure.inventory }
  return Array(taps.prefix(Int(count)))
}

func inspect() throws -> Snapshot {
  let taps = try tapList()
  let chrome = NSRunningApplication.runningApplications(
    withBundleIdentifier: Product.chrome.rawValue)
  let browsers = try Set(chrome.map(Product.chrome.verify))
  let browserPIDs = Set(browsers.map(\.pid))
  let owners = Set(
    taps.filter { browserPIDs.contains($0.processBeingTapped) }.map(\.tappingProcess))
  var helpers = Set<Instance>()
  for pid in owners where pid > 0 {
    guard let app = NSRunningApplication(processIdentifier: pid),
      app.bundleIdentifier == Product.helper.rawValue
    else { continue }
    helpers.insert(try Product.helper.verify(app))
  }
  return Snapshot(browsers: browsers, helpers: helpers, taps: taps)
}

func quitHelper(_ expected: Instance) throws {
  guard let app = NSRunningApplication(processIdentifier: expected.pid),
    try Product.helper.verify(app) == expected
  else { throw Failure.changed }
  // Address the specific running application, never a process-name match.
  guard app.terminate() else { throw Failure.denied }
}
