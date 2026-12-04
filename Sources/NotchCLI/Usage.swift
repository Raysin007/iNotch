import Foundation
import NotchProtocol

enum Usage {
    static let version = "0.1.0"

    static let text = """
    notch: post live activities to the iNotch app

    Usage:
      notch push <title> [--id ID] [--subtitle TEXT] [--progress N] [--icon SYMBOL] [--source NAME] [--url LINK]
          Create an activity (state running). Prints its id, so scripts can do
          ID=$(notch push "Deploying"). Without --id a short random id is made.
      notch update <id> [--title TEXT] [--subtitle TEXT] [--progress N] [--icon SYMBOL] [--url LINK]
          Change only the fields given. Also puts a waiting activity back to running.
      notch done [<title>] [--id ID] [--subtitle TEXT] [--sound] [--timeout SECONDS] [--url LINK]
      notch fail [<title>] [--id ID] [--subtitle TEXT] [--sound] [--timeout SECONDS] [--url LINK]
          Finish an activity. With --id, that one. Without, the most recently
          updated running one. If nothing is running, a new activity is created
          already finished, so `notch done "Build finished" --sound` works alone.
          The app shows a banner, keeps it listed for --timeout seconds, then
          removes it.
      notch wait [<title>] [--id ID] [--subtitle TEXT] [--sound] [--url LINK]
          Mark an activity as needing you: an agent asking a question, a script
          waiting for input. It is announced and keeps pulsing in the notch
          until the next push or update with its id.
      notch timer <length> [<title>] [--id ID] [--sound] [--url LINK]
          A countdown the app runs on its own: `notch timer 25m "Focus"`.
          Lengths: 25 (minutes), 90s, 1h30m, 1:30. The pill shows the time
          left and the banner appears when it ends.
      notch remove <id>        Remove an activity right away.
      notch clear              Remove every activity.
      notch list [--json]      Table of activities; --json prints the raw answer.
      notch ping               Prints "ok (protocol N)" when the app answers.
      notch run [--title TEXT] [--id ID] [--sound] [--source NAME] [--url LINK] -- <command> [args...]
          Run a command with a running activity for it, then post done or fail
          from its exit status. Exits with the command's exit code.
      notch install shell      Show terminal commands longer than 10 seconds (zsh, ~/.zshrc).
      notch install claude [--sound]
                               Show Claude Code sessions: working, needs you, finished
                               (adds hooks to ~/.claude/settings.json).
      notch install git [--global] [--ci] [--force]
                               Show git push in the current repository (a pre-push hook),
                               or in every repository with --global. --ci keeps the
                               activity going through the GitHub Actions runs the push
                               starts (needs gh, signed in).
      notch uninstall <shell|claude|git>
                               Undo the matching install.
      notch --help, -h         This text.
      notch --version          Version number.

    Progress is a percent from 0 to 100. --sound plays Glass on done, Basso on
    fail and Ping on wait. --icon takes an SF Symbol name, for example "hammer".
    --url is opened when the activity is clicked: a web page, an app link such
    as vscode://..., or an absolute file path.

    Environment:
      NOTCH_SOCKET   Socket path. Default: ~/Library/Application Support/Notch/notch.sock

    Exit codes:
      0 ok   1 the app returned an error   2 usage error   3 could not reach the app

    URL scheme (bundled app only):
      notch://push?id=deploy&title=Deploying%20site&progress=40
      notch://done?id=deploy&sound=1
    """
}
