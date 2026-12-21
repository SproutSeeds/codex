# Restore typing in Chrome on macOS

This is a one-time recovery tool for [openai/codex#49697](https://github.com/openai/codex/issues/49697).
Use it if a single physical keystroke produces two letters in Chrome after Computer Use.
A matching filter can be legitimate during automation. Its presence alone cannot diagnose doubled typing.

## Check first

On macOS 13 or later with Swift 5.9 or newer, run these commands from the repository root as your normal user.

```sh
cd scripts/chrome-keyboard
swift run chrome-keyboard --check
```

If the check finds the filter **and** typing doubles, finish any Computer Use work in **all apps**.
The next command asks the shared Computer Use helper to quit, which can interrupt active automation.

```sh
swift run chrome-keyboard --recover
```

Keep Chrome open. Tap a single letter in a blank address bar without pressing Return, then in an
ordinary text field. Check that each tap produces one letter. Automated typing may miss the problem.
The helper can start again on the next Computer Use session.

## Scope

The command reads CoreGraphics tap metadata. It never reads keystrokes, installs a tap, changes
settings, or sends data. It checks for an enabled, filtering tap with mask `0x1c00` targeting
Google Chrome stable. It checks the current user, process start times and Apple code signatures
for Chrome and the Computer Use helper. It rejects multiple matching helpers or a changing match.
Recovery sends one normal quit request and checks for three consecutive clear samples with the same
Chrome process still running. It never forces a quit or restarts Chrome.

Exit code 0 means no match, no running Chrome, or a verified filter release. Read the printed
result to distinguish them. Code 2 means a match in check mode. Code 1 means an inspection or
recovery failure. Code 64 means invalid arguments. `--check` is the default.

Run `swift test` in this directory. The recovery tests use synthetic registrations and a simulated
quit request. The underlying lifecycle fix belongs in the native helper. Check that it retires
the last session's filter after completion, cancellation and disconnect, and that concurrent
sessions and physical key events still work correctly.
