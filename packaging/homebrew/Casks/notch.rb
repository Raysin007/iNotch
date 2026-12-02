# Homebrew cask for iNotch.
#
# Lives in the tap repository `homebrew-notch` as `Casks/notch.rb`. Users run
#   brew tap GITHUB_USER/notch && brew install --cask notch
#
# After each release, set `version` and paste the sha256 printed by
# Scripts/release.sh. Replace GITHUB_USER with the GitHub user name.
#
# Stanza reference: https://docs.brew.sh/Cask-Cookbook
# Tap layout:       https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap
cask "notch" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_FROM_RELEASE_SH"

  url "https://github.com/GITHUB_USER/notch/releases/download/v#{version}/iNotch-#{version}.zip"
  name "iNotch"
  desc "Turns the MacBook notch into a live status surface you can script from the shell"
  homepage "https://github.com/GITHUB_USER/notch"

  depends_on macos: ">= :sonoma"

  app "iNotch.app"
  binary "#{appdir}/iNotch.app/Contents/Helpers/notch"

  zap trash: [
    "~/Library/Application Support/Notch",
  ]

  caveats <<~EOS
    iNotch is ad hoc signed, not notarised, so macOS blocks the first launch.

    Either: open iNotch.app once, then go to System Settings > Privacy & Security,
    scroll to the Security section and click "Open Anyway".
    https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac

    Or remove the quarantine flag from the terminal:
      xattr -r -d com.apple.quarantine "#{appdir}/iNotch.app"

    Then launch iNotch.app and check the command works:
      notch ping
  EOS
end
