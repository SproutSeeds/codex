import Foundation

let args = Array(CommandLine.arguments.dropFirst())
let usage = """
  Usage: chrome-keyboard [--check | --recover]
  The default --check reads keyboard filter metadata only.
  --recover asks the matching Computer Use helper to quit. This affects all apps.
  Finish active Computer Use tasks first. Chrome stays open.
  """
if args == ["--help"] {
  print(usage)
  exit(0)
}
guard args.isEmpty || args == ["--check"] || args == ["--recover"] else {
  fputs(usage + "\n", stderr)
  exit(64)
}
do {
  let outcome = try checkKeyboard(
    recover: args == ["--recover"], inspect: inspect, quit: quitHelper,
    wait: { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15)) })
  print(outcome.rawValue)
  exit(outcome == .detected ? 2 : 0)
} catch {
  let message = (error as? Failure)?.rawValue ?? "Inspection failed."
  fputs(message + "\n", stderr)
  exit(1)
}
