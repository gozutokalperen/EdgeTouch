cask "edgetouch" do
  version "1.0.0"
  sha256 "f64dee50e11f28c4786a806d1caecea9a3a299d63f1d2566f6c2f8a11347a280"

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
