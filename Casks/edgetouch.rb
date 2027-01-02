cask "edgetouch" do
  version "1.0.2"
  sha256 "81da13da311dc41b3ce409c014338b64fef4bf62f541d549943a1b7cb770b9bb"

  url "https://github.com/gozutokalperen/EdgeTouch/releases/download/v#{version}/EdgeTouch-#{version}-universal.dmg"
  name "EdgeTouch"
  desc "Turn the four edges of a MacBook Force Touch trackpad into smooth sliding controls"
  homepage "https://github.com/gozutokalperen/EdgeTouch"

  depends_on macos: ">= :ventura"

  app "EdgeTouch.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-cr", "#{appdir}/EdgeTouch.app"],
                   sudo: false
  end

  zap trash: [
    "~/Library/Preferences/com.alperengozutok.EdgeTouch.plist",
  ]
end
