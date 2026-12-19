import Foundation
import HaloShared

// `halo`: talks to the running Halo app over its Unix socket.
// It ships inside Halo.app/Contents/Helpers/halo; Settings → Automation can link it into your PATH.

let usage = """
usage: halo <command> [args]

  on | off | toggle             switch the logo on or off
  level <0-100>                 set the base brightness
  mode <name>                   steady, breathe, battery, mic, music, agents, load
  flash [pattern]               play a pattern (default: Notification); see `halo patterns`
  morse <text>                  flash text in Morse code
  done [--exit N] [--seconds S] [--command CMD]
                                signal that a command finished (blinks success or failure)
  shell-init zsh|bash           print a snippet that runs `halo done` after long commands
  patterns                      list built-in pattern names
  hook --agent claude|codex     (used by agent hooks) read hook JSON from stdin
  ping                          exit 0 if Halo is running
"""

var args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { print(usage); exit(2) }
args.removeFirst()

@MainActor func value(after flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

func sendOrFail(_ request: HaloRequest) -> Never {
    if HaloSocket.send(request) { exit(0) }
    FileHandle.standardError.write(Data("halo: the Halo app isn't running\n".utf8))
    exit(1)
}

/// The real path of this executable, for snippets that call back into it.
func selfPath() -> String {
    let raw = CommandLine.arguments[0]
    if raw.contains("/") { return URL(fileURLWithPath: raw).resolvingSymlinksInPath().path }
    for dir in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
        let candidate = "\(dir)/\(raw)"
        if FileManager.default.isExecutableFile(atPath: candidate) { return URL(fileURLWithPath: candidate).resolvingSymlinksInPath().path }
    }
    return raw
}

switch command {
case "hook":
    // Agent hooks must never slow the agent down or change its behaviour: no output, always exit 0.
    signal(SIGALRM) { _ in _exit(0) }
    alarm(2)
    let agent = AgentSignal.Agent(rawValue: value(after: "--agent") ?? "claude") ?? .claude
    let input = FileHandle.standardInput.readDataToEndOfFile()
    if let signal = AgentSignal.fromHookPayload(input, agent: agent) {
        HaloSocket.send(.agent(signal))
    }
    exit(0)

case "on": sendOrFail(.power(.on))
case "off": sendOrFail(.power(.off))
case "toggle": sendOrFail(.power(.toggle))
case "ping": exit(HaloSocket.send(.ping) ? 0 : 1)

case "level", "brightness":
    guard let raw = args.first, let v = Double(raw) else { print(usage); exit(2) }
    sendOrFail(.level(min(1, max(0, v > 1 ? v / 100 : v))))

case "mode":
    guard let name = args.first else { print(usage); exit(2) }
    sendOrFail(.mode(name.lowercased()))

case "flash":
    sendOrFail(.flash(pattern: args.isEmpty ? nil : args.joined(separator: " ")))

case "morse":
    guard !args.isEmpty else { print(usage); exit(2) }
    sendOrFail(.morse(args.joined(separator: " ")))

case "done":
    let code = value(after: "--exit").flatMap { Int32($0) } ?? 0
    let seconds = value(after: "--seconds").flatMap(Double.init)
    // Shell hooks run this in the background; staying quiet when Halo isn't running is fine.
    HaloSocket.send(.commandFinished(exitCode: code, command: value(after: "--command"), seconds: seconds))
    exit(0)

case "patterns":
    Pattern.builtIns.forEach { print($0.name) }

case "shell-init":
    let bin = selfPath()
    switch args.first ?? "zsh" {
    case "bash":
        print("""
        # Halo: blink the logo when a command that ran longer than $HALO_MIN_SECONDS (default 20) finishes.
        _halo_preexec() { [[ -n $COMP_LINE || $BASH_COMMAND == _halo_precmd* ]] && return; _halo_start=${_halo_start:-$SECONDS}; _halo_cmd=$BASH_COMMAND; }
        _halo_precmd() { local code=$?; if [[ -n $_halo_start ]]; then local e=$((SECONDS - _halo_start)); if (( e >= ${HALO_MIN_SECONDS:-20} )); then ("\(bin)" done --exit "$code" --seconds "$e" --command "$_halo_cmd" &); fi; fi; unset _halo_start; }
        trap '_halo_preexec' DEBUG
        PROMPT_COMMAND="_halo_precmd${PROMPT_COMMAND:+;$PROMPT_COMMAND}"
        """)
    default:
        print("""
        # Halo: blink the logo when a command that ran longer than $HALO_MIN_SECONDS (default 20) finishes.
        zmodload zsh/datetime
        autoload -Uz add-zsh-hook
        _halo_preexec() { _halo_cmd=$1; _halo_start=$EPOCHSECONDS }
        _halo_precmd() {
          local code=$?
          if [[ -n $_halo_start ]]; then
            local elapsed=$(( EPOCHSECONDS - _halo_start ))
            if (( elapsed >= ${HALO_MIN_SECONDS:-20} )); then
              "\(bin)" done --exit $code --seconds $elapsed --command "$_halo_cmd" &!
            fi
          fi
          unset _halo_start
        }
        add-zsh-hook preexec _halo_preexec
        add-zsh-hook precmd _halo_precmd
        """)
    }

case "-h", "--help", "help":
    print(usage)

default:
    print(usage)
    exit(2)
}
