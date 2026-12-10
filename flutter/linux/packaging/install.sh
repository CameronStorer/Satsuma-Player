#!/bin/sh
# Adds Satsuma Player to the app menu with its icon. Run it from the extracted folder.
# Remove with: rm ~/.local/share/applications/com.finsuma.satsuma.desktop ~/.local/share/icons/hicolor/512x512/apps/com.finsuma.satsuma.png
set -e
dir=$(cd "$(dirname "$0")" && pwd)
icons="$HOME/.local/share/icons/hicolor/512x512/apps"
apps="$HOME/.local/share/applications"
mkdir -p "$icons" "$apps"
cp "$dir/data/flutter_assets/assets/icon.png" "$icons/com.finsuma.satsuma.png"
cat > "$apps/com.finsuma.satsuma.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Satsuma Player
Comment=Music player for Navidrome
Exec="$dir/satsuma" %U
Icon=com.finsuma.satsuma
Terminal=false
Categories=AudioVideo;Audio;Player;Music;
StartupWMClass=satsuma
DESKTOP
update-desktop-database "$apps" 2>/dev/null || true
echo "Satsuma Player added to your app menu."
