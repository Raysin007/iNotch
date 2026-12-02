# The `notch` command

`notch` posts live activities to the Notch app from any shell. It talks to the
app over a local Unix socket; the app draws the pill, the banner and the list.

```
notch <command> [arguments] [options]
```

Every command exits 0 on success. See [Exit codes](#exit-codes).

## Concepts

- An activity has an id, a title, an optional subtitle, optional progress and a
  state: `running`, `succeeded` or `failed`.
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

```bash
ID=$(notch push "Deploying site" --progress 0 --icon paperplane)
notch push "Downloading model" --id dl --subtitle "2.1 GB"
```

### `notch update <id> [options]`

Changes only the fields you pass. Everything else stays as it was.

| Option | Meaning |
| --- | --- |
| `--title TEXT` | New title. |
| `--subtitle TEXT` | New subtitle. |
| `--progress N` | New percent, 0 to 100. |
| `--icon SYMBOL` | New SF Symbol. |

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

Everything after `--` is the command.

```bash
notch run --title "Tests" --sound -- npm test
notch run -- cargo build --release
notch run --title "Backup" --id backup -- rsync -a ~/Documents /Volumes/Backup/
```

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
