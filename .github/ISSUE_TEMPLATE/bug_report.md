---
name: Bug report
about: Something does not work as described
labels: bug
---

**What happened**

**What you expected**

**Steps to reproduce**

1.
2.

**Environment**

- macOS version:
- Mac model (and whether it has a notch):
- How you installed Notch (source, bundle, Homebrew):
- Output of `notch --version` and `notch ping`:

**Log**

Run the app with `NOTCH_DEBUG=1` and paste the relevant lines, or for the
bundled app: `log stream --predicate 'subsystem == "com.notchapp"' --level debug`
