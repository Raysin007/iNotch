# Posting to the notch from your own tools

Notch has no plugin API in the usual sense. It has something simpler: anything
that can run a command or open a local socket can post an activity. This page
shows the three ways in and a handful of patterns you can copy.

## The three ways in

### 1. The `notch` command

The easiest route. Works from any shell, any language that can spawn a process,
any tool with a "run a command" hook.

```bash
ID=$(notch push "Training model" --progress 0 --icon brain)
notch update "$ID" --progress 50
notch done "Model trained" --id "$ID" --sound
```

Full reference in [CLI.md](CLI.md).

### 2. The socket, from any language

The app listens on a Unix socket at
`~/Library/Application Support/Notch/notch.sock` (override with
`NOTCH_SOCKET`). Send one JSON object per line, read one JSON line back.
The format is in [PROTOCOL.md](PROTOCOL.md).

Python, standard library only:

```python
import json, os, socket

SOCK = os.environ.get("NOTCH_SOCKET",
    os.path.expanduser("~/Library/Application Support/Notch/notch.sock"))

def notch(**request):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.connect(SOCK)
        s.sendall((json.dumps(request) + "\n").encode())
        return json.loads(s.makefile().readline())

print(notch(command="push", id="train", title="Training model", progress=10))
notch(command="done", id="train", title="Model trained", sound=True)
```

Node, no dependencies:

```js
const net = require("net");
const os = require("os");

const SOCK = process.env.NOTCH_SOCKET
  || `${os.homedir()}/Library/Application Support/Notch/notch.sock`;

function notch(request) {
  return new Promise((resolve, reject) => {
    const sock = net.createConnection(SOCK);
    let buffer = "";
    sock.on("connect", () => sock.write(JSON.stringify(request) + "\n"));
    sock.on("data", (chunk) => {
      buffer += chunk;
      const end = buffer.indexOf("\n");
      if (end >= 0) { sock.end(); resolve(JSON.parse(buffer.slice(0, end))); }
    });
    sock.on("error", reject);
  });
}

await notch({ command: "push", id: "build", title: "Building", progress: 0 });
await notch({ command: "done", id: "build", title: "Build finished", sound: true });
```

In both cases, catch the connection error and move on. If the app is not
running, your job should still finish.

### 3. The URL scheme

For tools that can open a URL but not run a command, for example a Shortcuts
action or a browser bookmark. Needs the bundled app (`dist/iNotch.app`).

```bash
open "notch://push?id=deploy&title=Deploying%20site&progress=40"
open "notch://done?id=deploy&sound=1"
```

Field names are the same as in the JSON protocol. There is no reply.

## The built in sources

Before writing anything, try the three sources that ship with the CLI. Each is
one command and one to undo:

```bash
notch install shell     # terminal commands longer than 10 seconds
notch install claude    # Claude Code sessions: working, needs you, finished
notch install git       # git push in the current repository
```

Details in [CLI.md](CLI.md#notch-install-shellclaudegit-and-notch-uninstall-).
The rest of this page is for sources of your own.

## Three states worth knowing

- `running` is the default after `push`.
- `wait` marks an activity as needing the user. The notch announces it, then
  keeps it pulsing until the next `push` or `update`. Use it whenever your tool
  stops to ask a question.
- A `push` with `duration` (seconds) is a timer the app runs by itself.

And one field: `url`. Give every activity a link where that makes sense, such
as the CI run, the deploy preview or the log file. The user clicks the row or
the banner and lands there.

## Patterns

Every example below is also a file in [examples/](../examples/).

### Wrap a long command

The quickest win. Prefix any slow command with `notch run`. It posts a running
activity, passes stdin and stdout through, then posts done or fail from the exit
status and exits with that same status.

```bash
notch run --title "Full test suite" --sound -- npm test
notch run -- docker compose build
```

### A git pre-push hook

`notch install git` writes the hook that shows the push itself. If you also
run checks before a push, wrap them in `notch run` so the notch shows them
running and tells you the result. File: `examples/git-pre-push`.

```bash
#!/usr/bin/env bash
set -euo pipefail

# Show the push itself (what `notch install git` writes).
command -v notch >/dev/null 2>&1 && notch hook git-pre-push --git-pid "$PPID" "$@" 2>/dev/null || true

# Then the checks, inside notch run when the app is up.
if command -v notch >/dev/null 2>&1 && notch ping >/dev/null 2>&1; then
  exec notch run --title "Pre-push checks" --source git --sound -- npm test
fi
exec npm test
```

### An npm script

Add `notch run` to the scripts you wait on. File: `examples/package.json`.

```json
{
  "scripts": {
    "build": "vite build",
    "build:notch": "notch run --title \"Build\" --sound -- npm run build",
    "test:notch": "notch run --title \"Tests\" --sound -- vitest run"
  }
}
```

### A Makefile target

File: `examples/Makefile`.

```make
NOTCH := $(shell command -v notch 2>/dev/null)

build:
ifdef NOTCH
	$(NOTCH) run --title "make build" --source make --sound -- swift build
else
	swift build
endif
```

### Claude Code hooks

`notch install claude` adds these to `~/.claude/settings.json`. The same
entries work in a project's `.claude/settings.json` if you prefer per project
hooks. File: `examples/claude-code-hooks.json`.

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "notch hook claude" }] }],
    "PreToolUse":       [{ "hooks": [{ "type": "command", "command": "notch hook claude" }] }],
    "Notification":     [{ "hooks": [{ "type": "command", "command": "notch hook claude" }] }],
    "Stop":             [{ "hooks": [{ "type": "command", "command": "notch hook claude" }] }],
    "SessionEnd":       [{ "hooks": [{ "type": "command", "command": "notch hook claude" }] }]
  }
}
```

`notch hook claude` reads the event JSON on stdin and maps it to one activity
per session: `push` on a prompt, `update` with the tool or command before each
tool call, `wait` on a permission or question notification, `done` on stop,
`remove` when the session ends. It prints nothing and always exits 0, which
matters because Claude Code shows a hook's stdout in the conversation
([hooks reference](https://code.claude.com/docs/en/hooks)). Add `--sound` to
the command for a Ping when Claude needs you.

Other agents work the same way with the plain commands: `notch push` when a
run starts, `notch wait` when it stops to ask, `notch done` at the end.

### A deploy script with progress

Capture the id from `push`, update progress as steps finish, and trap errors so
a failed step posts `fail`. File: `examples/deploy.sh`.

```bash
#!/usr/bin/env bash
set -euo pipefail

ID=$(notch push "Deploying site" --progress 0 --icon paperplane --source deploy)
trap 'notch fail --id "$ID" --subtitle "a step failed" --sound' ERR

npm run build
notch update "$ID" --progress 40 --subtitle "Built"

rsync -a dist/ server:/var/www/site/
notch update "$ID" --progress 80 --subtitle "Uploaded"

ssh server 'sudo systemctl reload nginx'
notch done "Site is live" --id "$ID" --sound
```

## Good manners for a source

- Pick a stable `--id` for things that repeat, so a second run replaces the
  first instead of stacking pills.
- Set `--source` to something a person would recognise (`git`, `ci`, `agent`).
- Keep titles short; the pill is about 100 points wide on each side of the
  notch and truncates long text.
- Post `done` or `fail` for everything you `push`. A forgotten activity sits in
  the pill until someone runs `notch remove` or `notch clear`.
- Never block on the notch. If `notch ping` fails, do the work anyway.
