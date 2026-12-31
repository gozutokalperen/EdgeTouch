cask "edgetouch" do
  version "1.0.0"
  sha256 "5065f5aa408fd4c58011b48b2f75d1a649487e15e5b374332a2fb4e3b130e80d"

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
