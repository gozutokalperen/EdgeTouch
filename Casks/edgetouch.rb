cask "edgetouch" do
  version "1.0.1"
  sha256 "44884f635e8ddcac9630263fc9fd0de34ea765d532832ed11e5dd61e0f5353d8"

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
