import Foundation
import NotchProtocol

enum Usage {
    static let version = "0.1.0"

    static let text = """
    notch: post live activities to the Notch app

    Usage:
      notch push <title> [--id ID] [--subtitle TEXT] [--progress N] [--icon SYMBOL] [--source NAME]
          Create an activity (state running). Prints its id, so scripts can do
          ID=$(notch push "Deploying"). Without --id a short random id is made.
      notch update <id> [--title TEXT] [--subtitle TEXT] [--progress N] [--icon SYMBOL]
          Change only the fields given.
      notch done [<title>] [--id ID] [--subtitle TEXT] [--sound] [--timeout SECONDS]
      notch fail [<title>] [--id ID] [--subtitle TEXT] [--sound] [--timeout SECONDS]
          Finish an activity. With --id, that one. Without, the most recently
          updated running one. If nothing is running, a new activity is created
          already finished, so `notch done "Build finished" --sound` works alone.
          The app shows a banner, keeps it listed for --timeout seconds, then
          removes it.
      notch remove <id>        Remove an activity right away.
      notch clear              Remove every activity.
      notch list [--json]      Table of activities; --json prints the raw answer.
      notch ping               Prints "ok (protocol N)" when the app answers.
      notch run [--title TEXT] [--id ID] [--sound] [--source NAME] -- <command> [args...]
          Run a command with a running activity for it, then post done or fail
          from its exit status. Exits with the command's exit code.
      notch --help, -h         This text.
      notch --version          Version number.

    Progress is a percent from 0 to 100. --sound plays Glass on done and Basso
    on fail. --icon takes an SF Symbol name, for example "hammer".

    Environment:
      NOTCH_SOCKET   Socket path. Default: ~/Library/Application Support/Notch/notch.sock

    Exit codes:
      0 ok   1 the app returned an error   2 usage error   3 could not reach the app

    URL scheme (bundled app only):
      notch://push?id=deploy&title=Deploying%20site&progress=40
      notch://done?id=deploy&sound=1
    """
}
