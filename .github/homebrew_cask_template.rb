cask "prismgate" do
  version "VERSION"

  on_macos do
    arch arm: "arm64", intel: "amd64"

    sha256 arm:   "ARM_SHA256",
           intel: "AMD_SHA256"

    url "https://github.com/MikeKen-Ken/FlClash/releases/download/v#{version}/PrismGate-#{version}-macos-#{arch}.dmg"
  end

  name "PrismGate"
  desc "Multi-platform proxy client based on ClashMeta"
  homepage "https://github.com/MikeKen-Ken/FlClash"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on :macos

  app "PrismGate.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args:           ["-rd", "com.apple.quarantine", "{{appdir}}/PrismGate.app"],
        writable_paths: ["PrismGate.app"],
        writable_base:  :appdir
  end

  uninstall quit: "io.mikeken.prismgate"

  zap trash: [
    "~/Library/Application Support/io.mikeken.prismgate",
    "~/Library/Caches/io.mikeken.prismgate",
    "~/Library/Preferences/io.mikeken.prismgate.plist",
    "~/Library/Saved Application State/io.mikeken.prismgate.savedState",
  ]
end
