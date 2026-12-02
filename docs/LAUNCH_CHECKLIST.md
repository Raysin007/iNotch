# Launch checklist

Everything needed to take Notch from this repository to a public GitHub
release with a Homebrew tap. Items marked **you** need a decision or an account
that only the maintainer has. Everything else is prepared in the tree.

## 1. Decide the licence (**you**, blocks everything below)

The plan is open core: a free local app, paid hosted or team features later.
Two options are on the table.

**MIT or Apache 2.0 (permissive)**

- Anyone can use, change, redistribute and sell the code, including in closed
  products. Apache 2.0 adds an explicit patent grant and a requirement to note
  changes; MIT is shorter.
- Open core works because you own the paid parts and simply do not publish
  them. Nothing stops a third party from building a competing paid layer on top
  of the free core.
- Contributions: with Apache 2.0 the licence itself covers inbound
  contributions under the same terms. A CLA is still useful to keep the right to
  relicense later, which matters if paid features ever share code with the
  core.

**GPL v3 plus a CLA (copyleft)**

- Anyone who distributes a changed version must publish their changes under
  GPL v3. Competing closed forks are not allowed.
- Open core works only through the CLA: every contributor grants you the right
  to ship their code under other terms, so you can combine the core with
  proprietary paid features. Without a CLA you could not do that once outside
  code is merged.
- Some companies will not use or contribute to GPL software. Boring Notch and
  Atoll are GPL v3; staying away from their code is required either way.

Whichever you pick: add a `LICENSE` file at the root, put the licence name in
the README under "Licence", in the cask's `desc` if you want, and in
`CHANGELOG.md`. Delete the "not chosen yet" sentences in README.md and
CONTRIBUTING.md.

## 2. Set up the CLA (**you**)

Required before the first outside pull request is merged, for both licence
options.

- Pick a text. The Apache Individual CLA is a common base for permissive
  projects; for GPL plus CLA a copyright assignment or a broad licence grant is
  typical. Have it checked if you can.
- Pick a flow. Simplest: a `CLA.md` in the repo and a sentence in
  CONTRIBUTING.md that opening a pull request means agreeing to it. More
  robust: a CLA bot that comments on pull requests and records signatures.
- Update CONTRIBUTING.md: replace "not in place yet" with the actual process.

## 3. Create the GitHub repository (**you**)

- Name suggestion: `notch`. The working name is a placeholder; if you rename
  the app, search the tree for `Notch.app`, `notch.rb` and `homebrew-notch`.
- Push the `main` branch.
- Replace `GITHUB_USER` with your GitHub user name in: `README.md`,
  `docs/INSTALL.md`, `packaging/homebrew/Casks/notch.rb`.
- Enable Issues. The templates in `.github/ISSUE_TEMPLATE/` are ready.
- Add topics: `macos`, `swift`, `swiftui`, `notch`, `dynamic-island`, `cli`.

## 4. Create the Homebrew tap (**you**)

Homebrew finds a personal tap by repository name: `homebrew-<name>` on
GitHub, casks in a `Casks/` folder
([How to Create and Maintain a Tap](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap)).

- Create a repository named `homebrew-notch`.
- Copy `packaging/homebrew/Casks/notch.rb` into `Casks/notch.rb` in that repo.
- Leave `version` and `sha256` as they are until the first release exists.

Users will then run `brew tap GITHUB_USER/notch && brew install --cask notch`.

## 5. First release

Prepared: `Scripts/bundle.sh` builds `dist/Notch.app`; `Scripts/release.sh`
zips it and prints the sha256 and the next steps.

1. Make sure `swift build` and `swift test` pass and the smoke run works.
2. Set the version in `CHANGELOG.md`: change `[0.1.0] - Unreleased` to
   `[0.1.0] - YYYY-MM-DD`.
3. Run `Scripts/release.sh 0.1.0`. It builds the bundle, writes
   `dist/Notch-0.1.0.zip` and prints its sha256. It does not tag or push.
4. Test the zip on a clean user account or another Mac if you can: unzip, go
   through Open Anyway, run `notch ping`.
5. Tag and publish (**you**, needs `gh` logged in):

   ```bash
   git tag v0.1.0
   git push origin main --tags
   gh release create v0.1.0 dist/Notch-0.1.0.zip \
     --title "Notch 0.1.0" --notes-file <(sed -n '/## \[0.1.0\]/,/## \[/p' CHANGELOG.md)
   ```

6. Update the cask in `homebrew-notch`: set `version "0.1.0"` and paste the
   sha256 printed by `release.sh`. Commit and push.
7. Verify as a user: `brew tap GITHUB_USER/notch && brew install --cask notch`,
   then `notch ping`. Run `brew audit --cask notch` and `brew style notch` from
   inside the tap and fix anything they flag
   ([Cask Cookbook](https://docs.brew.sh/Cask-Cookbook)).

## 6. Before you announce

- Read README.md once more as a stranger. Check every link.
- Record a short screen capture: `notch push`, the pill, `notch done --sound`,
  the banner, hover to open. Put it at the top of the README.
- Fill in the Credits section of README.md, or remove the heading.
- Confirm the Gatekeeper steps in `docs/INSTALL.md` on the macOS version you
  ship on; Apple moves these settings between releases.
- Decide what you tell people about media: the README already says it is
  deliberately small and why. Keep that honest.

## 7. Announce (**you**)

Suggested order, one at a time so you can keep up with issues:

1. A GitHub Discussions or pinned issue post with the roadmap and the licence
   choice.
2. Hacker News "Show HN" with the signature feature in the title, for example
   "Show HN: Notch, a scriptable Dynamic Island for the MacBook notch".
3. Mac and Swift communities you already read. Lead with the two commands.
4. A short thread on social with the capture.

## 8. After launch

- Watch the issues for Gatekeeper and permission problems first; those are
  the most likely.
- Consider an Apple Developer account for signing and notarisation once there
  is traction. It removes the Open Anyway step for every user.
- Keep `CHANGELOG.md` current and cut small releases with `Scripts/release.sh`.

## Summary of what is blocked on you

| Item | Why |
| --- | --- |
| Licence choice and LICENSE file | Legal decision |
| CLA text and flow | Legal decision |
| GitHub repository and `GITHUB_USER` replacement | Needs your account |
| `homebrew-notch` tap repository | Needs your account |
| `git tag`, `git push`, `gh release create` | Needs your credentials |
| Cask version and sha256 after release | Needs the published zip |
| Announcements | Your voice |
