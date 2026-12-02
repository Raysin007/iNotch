# Wire protocol

How clients talk to the Notch app. The `notch` command is one client; your
script can be another. The Swift types live in
`Sources/NotchProtocol/Messages.swift` and `Sources/NotchProtocol/Activity.swift`
and are the source of truth.

Protocol version: **1**. The app sends its version in every response. The
number is bumped only when the format changes in a way old clients cannot read.

## Transport

- A Unix domain socket. Default path:
  `~/Library/Application Support/Notch/notch.sock`. The `NOTCH_SOCKET`
  environment variable overrides it, for both the app and the CLI.
- Framing is NDJSON: each request is one JSON object on one line, ended by a
  newline (`\n`). The app answers with one JSON `Response` line per request.
- You may send several requests on one connection, or open a new connection
  for each. The CLI opens one per command.
- Dates are ISO 8601 strings. Keys in responses are sorted.

Unix socket paths are limited to about 104 bytes on macOS
([Apple forums](https://developer.apple.com/forums/thread/756756)), which a path
under the home directory fits. Keep that in mind when you set `NOTCH_SOCKET`.

## Try it with `nc`

```bash
printf '%s\n' '{"command":"ping"}' | nc -U "$HOME/Library/Application Support/Notch/notch.sock"
```

Expected answer:

```json
{"ok":true,"version":1}
```

Push and finish an activity the same way:

```bash
SOCK="$HOME/Library/Application Support/Notch/notch.sock"
printf '%s\n' '{"command":"push","id":"deploy","title":"Deploying site","progress":40}' | nc -U "$SOCK"
printf '%s\n' '{"command":"done","id":"deploy","title":"Site is live","sound":true}' | nc -U "$SOCK"
```

## Request

One JSON object. `command` is required; the other fields depend on the command
and are optional.

| Field | Type | Meaning |
| --- | --- | --- |
| `command` | string | One of `push`, `update`, `done`, `fail`, `wait`, `remove`, `clear`, `list`, `ping`. |
| `id` | string | Activity id. Clients choose it so later requests find the same activity. |
| `title` | string | Title. |
| `subtitle` | string | Second line. |
| `progress` | number | Percent, 0 to 100. Omit for indeterminate. Values outside the range are clamped. |
| `icon` | string | SF Symbol name. |
| `source` | string | Who posted it: `cli`, `url`, `git`, `agent` and so on. Free text. |
| `sound` | boolean | Play a sound: on `done` and `fail` when the activity finishes, on `wait` at once, on a timer `push` when the time is up. |
| `timeout` | number | Seconds to keep a finished activity before it disappears. Omit for the app default (60). |
| `url` | string | Opened when the user clicks the activity. Any URL with a scheme (`https://`, `vscode://`, `file://`) or an absolute path. Relative paths and bare host names are refused. |
| `duration` | number | `push` only. Seconds the activity runs before the app marks it done on its own: a timer. The app fills in `progress` from the time left. At most 86400. |

### Commands

| Command | Effect | Fields used |
| --- | --- | --- |
| `push` | Create an activity, or replace one with the same id. State becomes `running`. With `duration`, a timer. | `id`, `title`, `subtitle`, `progress`, `icon`, `source`, `url`, `duration`, `sound` |
| `update` | Change fields of a live activity. Only fields present in the request change. A `waiting` activity goes back to `running`. | `id` (required), `title`, `subtitle`, `progress`, `icon`, `url` |
| `done` | Mark an activity succeeded. | `id`, `title`, `subtitle`, `sound`, `timeout`, `url` |
| `fail` | Mark an activity failed. | `id`, `title`, `subtitle`, `sound`, `timeout`, `url` |
| `wait` | Mark an activity as waiting for the user. Announced like a finished one, but stays live. | `id`, `title`, `subtitle`, `sound`, `url` |
| `remove` | Remove an activity immediately, whatever its state. | `id` (required) |
| `clear` | Remove every activity. | none |
| `list` | Return every activity the app holds. | none |
| `ping` | Health check. | none |

For `done`, `fail` and `wait` without an `id`, the app picks the most recently
updated running activity, or creates a new activity in that state when nothing
is running. The CLI relies on this for `notch done "Build finished"`.

A `push` without `url` keeps the link the activity already had, like `source`.
A `push` with `duration` restarts the countdown even when the id is running.

Example request lines:

```json
{"command":"push","id":"deploy","title":"Deploying site","progress":40}
{"command":"update","id":"deploy","progress":70}
{"command":"done","id":"deploy","title":"Site is live","sound":true}
{"command":"fail","id":"deploy","subtitle":"exit code 1","url":"https://ci.example.com/runs/42"}
{"command":"wait","id":"agent","title":"Claude needs you","subtitle":"Allow Bash?","sound":true}
{"command":"push","id":"focus","title":"Focus","duration":1500,"sound":true}
{"command":"list"}
```

## Response

| Field | Type | Meaning |
| --- | --- | --- |
| `ok` | boolean | `true` when the request succeeded. |
| `version` | number | Protocol version, currently `1`. |
| `id` | string | The id of the activity the request touched, when there is one. For `push` without an id this is the generated one. |
| `activities` | array | Filled for `list`, and for commands that changed something, so a client can print the current state without a second round trip. |
| `error` | string | Present when `ok` is `false`. A short human readable message. |

Example:

```json
{"activities":[{"id":"deploy","progress":40,"source":"cli","startedAt":"2026-12-02T10:00:00Z","state":"running","title":"Deploying site","updatedAt":"2026-12-02T10:00:00Z"}],"id":"deploy","ok":true,"version":1}
```

An error:

```json
{"error":"no activity with id deploy","ok":false,"version":1}
```

## Activity

The objects inside `activities`.

| Field | Type | Meaning |
| --- | --- | --- |
| `id` | string | Stable id. |
| `title` | string | Title. |
| `subtitle` | string | Optional second line. |
| `progress` | number | Percent 0 to 100, or absent when indeterminate. |
| `state` | string | `running`, `waiting`, `succeeded` or `failed`. `waiting` counts as live. |
| `icon` | string | Optional SF Symbol name. |
| `source` | string | Who posted it. |
| `startedAt` | string | ISO 8601 date when the activity was created. |
| `updatedAt` | string | ISO 8601 date of the last change. |
| `endedAt` | string | ISO 8601 date when it finished. Absent while running or waiting. |
| `url` | string | Optional link, as given. |
| `endsAt` | string | Timers only: ISO 8601 date when the countdown ends. Cleared when it finishes. |

## URL scheme

The bundled app accepts the same fields as query parameters on a `notch://`
URL, with the command as the host:

```
notch://push?id=deploy&title=Deploying%20site&progress=40
notch://done?id=deploy&sound=1
```

Booleans take `1` or `true`. There is no reply on this path. URL schemes need
an app bundle whose Info.plist declares `CFBundleURLTypes`
([Apple docs](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app)),
so links only work with `dist/iNotch.app` from `Scripts/bundle.sh`, not with
`swift run`.

## Writing a client

1. Connect to the socket path, honouring `NOTCH_SOCKET` if set.
2. Write one JSON object followed by `\n`.
3. Read one line and parse it as `Response`.
4. Treat a connection failure as "the app is not running" and carry on. A
   status surface should never block the work it reports on.

Language examples are in [PLUGINS.md](PLUGINS.md).
