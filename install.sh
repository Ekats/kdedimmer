#!/bin/bash
set -e

cd "$(dirname "$0")"

echo "Building kdedimmer..."
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build

echo "Installing binary to ~/.local/bin..."
mkdir -p ~/.local/bin
# install replaces the file instead of writing into it, so it works while running
install -m755 build/kdedimmer ~/.local/bin/

echo "Installing tray applet..."
mkdir -p ~/.local/share/plasma/plasmoids
rm -rf ~/.local/share/plasma/plasmoids/org.kde.kdedimmer
cp -r plasmoid ~/.local/share/plasma/plasmoids/org.kde.kdedimmer

echo "Installing systemd user service..."
mkdir -p ~/.config/systemd/user
sed 's|/usr/bin/kdedimmer|'"$HOME"'/.local/bin/kdedimmer|' kdedimmer.service > ~/.config/systemd/user/kdedimmer.service

echo "Reloading systemd and enabling service..."
systemctl --user daemon-reload
systemctl --user enable kdedimmer
systemctl --user restart kdedimmer

echo "Done! kdedimmer is now running."
echo ""
echo "If the tray icon is missing or outdated, restart Plasma:"
echo "  systemctl --user restart plasma-plasmashell"
echo ""
echo "Commands:"
echo "  kdedimmer +5       Increase opacity"
echo "  kdedimmer -5       Decrease opacity"
echo "  kdedimmer set 50   Set to 50%"
echo "  kdedimmer toggle   Toggle on/off"
echo "  kdedimmer status   Check status"
