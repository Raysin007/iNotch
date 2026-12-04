# The `notch` command

`notch` posts live activities to the Notch app from any shell. It talks to the
app over a local Unix socket; the app draws the pill, the banner and the list.

```
notch <command> [arguments] [options]
```

Every command exits 0 on success. See [Exit codes](#exit-codes).

## Concepts

- An activity has an id, a title, an optional subtitle, optional progress, an
  optional link and a state: `running`, `waiting`, `succeeded` or `failed`.
  `waiting` means live but stuck until you do something, for example an agent
  asking a question. It is shown with a pulse and sorts above running ones.
- A link (`--url`) is opened when you click the activity in the list or on its
  banner: a web page such as the CI run, an app link such as `vscode://...`, or
  an absolute file path.
- Progress is a percent from 0 to 100, everywhere: CLI flags, JSON and URLs.
  No progress means indeterminate and the pill shows a spinner.
- Ids are strings you choose. Without `--id`, `notch push` generates a short
  random one (8 lowercase hex characters) and prints it, so scripts can keep it.
- A running activity shows as a compact pill either side of the notch. When it
  finishes, the app announces it in a banner under the notch for a few seconds
  (`NotchTheme.Timing.alertSeconds`, 4 seconds), keeps it in the list for a
  while (`--timeout`, default `NotchTheme.Timing.finishedActivitySeconds`, 60
  seconds) and then removes it.
- Icons are SF Symbol names, for example `hammer`, `paperplane`,
  `arrow.down.circle`. Without one the app picks a default from the state.

## Commands

### `notch push <title> [options]`

Creates an activity in the running state and prints its id on stdout.

| Option | Meaning |
| --- | --- |
| `--id ID` | Use this id. Pushing again with the same id replaces the activity. |
| `--subtitle TEXT` | Second line under the title. |
| `--progress N` | Percent, 0 to 100. Omit for a spinner. |
| `--icon SYMBOL` | SF Symbol name. |
| `--source NAME` | Who posted it, free text such as `git`, `ci`, `agent`. Default `cli`. |
| `--url LINK` | Opened when the activity is clicked. Kept when you push the same id again without one. |

```bash
ID=$(notch push "Deploying site" --progress 0 --icon paperplane)
notch push "Downloading model" --id dl --subtitle "2.1 GB"
notch push "CI running" --id ci --url "https://github.com/me/app/actions/runs/42"
```

### `notch update <id> [options]`

Changes only the fields you pass. Everything else stays as it was.

| Option | Meaning |
| --- | --- |
| `--title TEXT` | New title. |
| `--subtitle TEXT` | New subtitle. |
| `--progress N` | New percent, 0 to 100. |
| `--icon SYMBOL` | New SF Symbol. |
| `--url LINK` | New link. |

An update also puts a `waiting` activity back to `running`, since news from
the script means it is no longer stuck.

```bash
notch update "$ID" --progress 60 --subtitle "Uploading assets"
```

### `notch done [<title>] [options]` and `notch fail [<title>] [options]`

Finish an activity. `done` marks it succeeded, `fail` marks it failed. The
banner shows under the notch, then the activity stays in the list until its
timeout runs out.

| Option | Meaning |
| --- | --- |
| `--id ID` | Finish this activity. The title and `--subtitle`, if given, replace the old ones. |
| `--subtitle TEXT` | Subtitle to show on the finished activity. |
| `--sound` | Play a system sound: Glass on `done`, Basso on `fail`. |
| `--timeout SECONDS` | How long the finished activity stays in the list. Default 60. |
| `--url LINK` | Link to open when the banner or the row is clicked, for example the deploy that just went live. |

How the target is chosen:

1. With `--id`, that activity is finished.
2. Without `--id`, if a running activity exists, the most recently updated
   running one is finished.
3. Without `--id` and with nothing running, a new activity is created that is
   already finished. So `notch done "Build finished" --sound` works on its own as
   a one off announcement.

```bash
notch done "Site is live" --id "$ID" --sound
notch fail --id "$ID" --subtitle "exit code 1" --sound
notch done "Build finished" --sound
notch done "Backup complete" --timeout 300
notch done "Preview deployed" --url "https://my-app-git-feature.vercel.app"
```

### `notch wait [<title>] [options]`

Marks an activity as needing you. It is announced in the banner like a finished
one, then keeps pulsing in the compact pill until a `push` or `update` with its
id puts it back to running, or `done`, `fail` or `remove` ends it. The target
is chosen the same way as for `done`: `--id`, else the most recently updated
running activity, else a new one from the title.

| Option | Meaning |
| --- | --- |
| `--id ID` | The activity to mark. |
| `--subtitle TEXT` | What is needed, for example the question being asked. |
| `--sound` | Play Ping. |
| `--url LINK` | Where to go to answer, for example a terminal or a web page. |

```bash
notch wait "Claude needs you" --id claude --subtitle "Allow Bash?" --sound
notch wait --id backup --subtitle "Waiting for the disk password"
```

### `notch timer <length> [<title>] [options]`

A countdown the app runs on its own, so no process has to stay around. The
pill shows the time left, the ring fills up, and when the time is up the app
marks it done, shows the banner and plays a sound if asked.

Lengths: a bare number is minutes (`25`), otherwise use units (`90s`, `1h30m`,
`2m 30s`) or clock style (`1:30` is one minute thirty, `1:30:00` is ninety
minutes). At most 24 hours. The default title is `Timer`.

| Option | Meaning |
| --- | --- |
| `--id ID` | Use this id. Running `timer` again with the same id restarts it. |
| `--sound` | Play Glass when the time is up. |
| `--url LINK` | Opened when clicked. |
| `--icon SYMBOL` | SF Symbol. Default `timer`. |

```bash
notch timer 25m "Focus" --sound
notch timer 3:00 "Tea"
notch timer 1h "Standup prep" --id standup
```

### `notch remove <id>`

Removes an activity immediately, whatever its state. No banner.

### `notch clear`

Removes every activity.

### `notch list [--json]`

Prints a table of the activities the app holds: id, state, progress, title.

```
$ notch list
ID        STATE      PROGRESS  TITLE
a3f9c01e  running    60        Deploying site
dl        running    -         Downloading model
```

With `--json` it prints the raw `Response` JSON from the app, see
[PROTOCOL.md](PROTOCOL.md). Handy with `jq`:

```bash
notch list --json | jq '.activities[] | select(.state == "running") | .id'
```

### `notch ping`

Prints `ok (protocol N)` and exits 0 when the app answers. Use it at the top of
a script to decide whether to post at all:

```bash
if notch ping >/dev/null 2>&1; then
  notch push "Running tests" --id tests
fi
```

### `notch run [options] -- <command> [args...]`

Wraps a command. It posts a running activity, runs the command with stdin,
stdout and stderr passed straight through, then posts `done` or `fail` from the
exit status with a subtitle like `exit 0 in 1m 12s`. `notch run` exits with the
command's own exit code, so it is safe to drop into existing scripts.

| Option | Meaning |
| --- | --- |
| `--title TEXT` | Title of the activity. Defaults to the command line. |
| `--id ID` | Use this id instead of a generated one. |
| `--sound` | Play a sound when the command finishes. |
| `--source NAME` | Source label. Default `cli`. |
| `--url LINK` | Link to open when the activity is clicked. |

Everything after `--` is the command.

```bash
notch run --title "Tests" --sound -- npm test
notch run -- cargo build --release
notch run --title "Backup" --id backup -- rsync -a ~/Documents /Volumes/Backup/
```

### `notch install <shell|claude|git>` and `notch uninstall <...>`

The built in sources. Each writes a small piece of configuration into your
own files and `uninstall` takes it out again. The same switches are in the
app's settings window (status bar icon, then Settings), which is the easier
way to turn them on and off.

The hooks call `notch` by name when it is on your PATH. When it is not, they
call the copy that ran the install by its full path, so they still work; the
command says so. If you later move that copy, run the install again.

#### `notch install shell`

Shows any terminal command that runs longer than 10 seconds, and announces
how it ended. zsh only, which is the macOS default shell. It writes
`~/Library/Application Support/Notch/notch.zsh` and adds one line to
`~/.zshrc` that sources it. Open a new terminal afterwards.

Set `NOTCH_MIN_SECONDS` to change the threshold:

```bash
export NOTCH_MIN_SECONDS=30
```

How it works: a `preexec` hook notes the start time and starts a detached
waiter that posts the activity after the delay. The `precmd` hook measures the
elapsed time: under the delay it cancels the waiter, otherwise it posts `done`
or `fail` from the exit status, in the background so a slow app never holds up
the prompt. `exec`, `exit` and `logout` are skipped, since no prompt follows
them. Only the first line of a multi-line command is used as the title
([zsh hook functions](https://zsh.sourceforge.io/Doc/Release/Functions.html#Hook-Functions)).

#### `notch install claude [--sound]`

Shows each Claude Code session as one activity: running while Claude works,
with the current tool or command as the subtitle; waiting, with a pulse, when
Claude asks for a permission or an answer; done when it stops. The hooks are
added to `~/.claude/settings.json` for the `UserPromptSubmit`, `PreToolUse`,
`Notification`, `Stop` and `SessionEnd` events, next to any hooks you already
have. A copy of the previous file is kept as `settings.json.bak`. The entries
run `notch hook claude`, which reads the event Claude Code puts on stdin
([Claude Code hooks reference](https://code.claude.com/docs/en/hooks)).

With `--sound`, Ping plays when Claude needs you and Glass when it finishes.
Clicking the activity opens the project folder in Finder.

#### `notch install git [--global] [--ci] [--force]`

Shows `git push`: `Pushing main to origin` while it runs, then `Pushed main
to origin` or `Push to origin failed`. `git push --dry-run` shows nothing, and
a push of tags only counts as done once git exits, since tags have no tracking
branch to check.

Without `--global` it covers the current repository by writing
`.git/hooks/pre-push` (or wherever `git rev-parse --git-path hooks` points).
An existing hook is left alone unless you pass `--force`; the message shows the
lines to add by hand instead.

With `--global`, which is what the settings window switch uses, it covers
every repository: it writes a hooks folder under
`~/Library/Application Support/Notch/git-hooks` and sets git's global
`core.hooksPath` to it. git then runs hooks only from that folder
([git config, core.hooksPath](https://git-scm.com/docs/git-config#Documentation/git-config.txt-corehooksPath)),
so the folder holds a small delegate for every hook name that hands over to the
repository's own hook in `.git/hooks`, with the same arguments and input. A
repository that sets its own `core.hooksPath`, as husky does, is unaffected,
because repository config wins over global config. If your global config
already has a `core.hooksPath`, the command refuses and leaves it alone.
`notch uninstall git --global` unsets the path and removes the folder.

How it works: git runs the hook before the transfer, so the hook posts the
activity and leaves a small waiter behind that watches for git to exit, then
checks whether the remote tracking branch now points at the commit that was
pushed ([githooks, pre-push](https://git-scm.com/docs/githooks#_pre_push)).
When both the global hook and a repository's own hook carry the iNotch line,
the push is still shown once: the first hook to run claims it.

With `--ci`, a push to GitHub keeps going after it lands: the same activity
waits for the GitHub Actions runs the push started, shows `CI running` with
jobs done out of jobs total, then `CI passed` or `Lint failed` with the failing
job. Clicking it opens the run. It uses your own
[GitHub CLI](https://cli.github.com) and its sign in (`brew install gh`, then
`gh auth login`), through `gh run list` and `gh run view`
([manual](https://cli.github.com/manual/gh_run_list)). Without gh, for other
hosts, or when the push starts no runs within 90 seconds, it ends with a plain
`Pushed`. It stops following after two hours. The settings window has this as
"Follow GitHub Actions after the push", under git push.

### `notch hook <kind>`

The commands the hooks above call. They read their input from stdin, print
nothing on stdout and always exit 0, so a closed app never breaks a push or a
chat. You do not normally run them yourself.

### `notch --help`, `notch -h`, `notch --version`

Print the usage text or the version and exit 0.

## Environment

| Variable | Meaning |
| --- | --- |
| `NOTCH_SOCKET` | Path of the socket to connect to. Default `~/Library/Application Support/Notch/notch.sock`. Set it to run a second app instance side by side, or in tests. |

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | Success. |
| 1 | The app answered with an error, for example an unknown id. The message is on stderr. |
| 2 | Usage error: unknown command, missing argument, bad flag. |
| 3 | Could not connect. stderr says `notch: cannot reach the Notch app. Is it running?` |

`notch run` is the exception: on success it exits with the wrapped command's
exit code.

## URL scheme

The bundled app also accepts `notch://` links with the same field names as the
JSON protocol. This only works from `dist/iNotch.app` (built by
`Scripts/bundle.sh`), because macOS reads URL schemes from an app bundle's
Info.plist ([Apple docs](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app)).

```bash
open "notch://push?id=deploy&title=Deploying%20site&progress=40"
open "notch://update?id=deploy&progress=80"
open "notch://done?id=deploy&sound=1"
```

Boolean fields take `1` or `true`. Percent encode spaces and special
characters. The URL scheme sends no reply, so use the CLI or the socket when
you need the id or the activity list back.

## A complete example

```bash
#!/usr/bin/env bash
set -euo pipefail

ID=$(notch push "Deploying site" --progress 0 --icon paperplane --source deploy)
trap 'notch fail --id "$ID" --subtitle "step failed" --sound' ERR

npm run build
notch update "$ID" --progress 40 --subtitle "Built"

rsync -a dist/ server:/var/www/site/
notch update "$ID" --progress 80 --subtitle "Uploaded"

ssh server 'sudo systemctl reload nginx'
notch done "Site is live" --id "$ID" --sound
```

More patterns in [PLUGINS.md](PLUGINS.md) and the [examples](../examples/) folder.
