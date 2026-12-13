cask "sncfwifi" do
  version :latest
  sha256 :no_check

  url "https://github.com/antvgr/sncfwifi-macwidget/releases/latest/download/TripBar.zip"
  name "TripBar"
  desc "Menu bar widget showing live journey info from onboard train and plane WiFi"
  homepage "https://github.com/antvgr/sncfwifi-macwidget"

  depends_on macos: :big_sur

  app "TripBar.app"

  zap trash: [
    "~/Library/Preferences/fr.sncf.wifi-widget.plist",
    "~/Library/Caches/fr.antvgr.tripbar",
    "~/Library/Preferences/fr.antvgr.tripbar.plist",
    "~/Library/Saved Application State/fr.antvgr.tripbar.savedState",
  ]

  caveats do
    <<~EOS
      Ce cask a été renommé : l'app s'appelle désormais TripBar. Passez au nouveau nom avec
        brew uninstall --cask sncfwifi && brew install --cask tripbar

      TripBar est signée en ad-hoc (non notarisée par Apple). macOS peut la bloquer au
      premier lancement. Pour l'autoriser :
        xattr -dr com.apple.quarantine "#{appdir}/TripBar.app"
      ou faites un clic droit sur l'app dans le Finder puis « Ouvrir ».

      Ce cask tire toujours la dernière release publiée, mais sans numéro de version :
      `brew upgrade` ne détecte donc pas les nouveautés. Pour mettre à jour :
        brew reinstall --cask tripbar
    EOS
  end
end
