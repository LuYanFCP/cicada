#!/bin/sh
set -e
src="$(cd "$(dirname "$0")" && pwd)"
lib="$HOME/.local/lib/thoth"; bin="$HOME/.local/bin"; share="$HOME/.local/share"
if [ "$1" = "--remove" ]; then
  rm -rf "$lib" "$bin/thoth" "$share/applications/work._0xnullpath.thoth.desktop" "$share/icons/hicolor/scalable/apps/thoth.svg" \
         "${XDG_CONFIG_HOME:-$HOME/.config}/autostart/work._0xnullpath.thoth.desktop"
  python3 - <<'PY' 2>/dev/null || true
from gi.repository import Gio
schema = "org.gnome.settings-daemon.plugins.media-keys"
if Gio.SettingsSchemaSource.get_default().lookup(schema, True):
    keys = Gio.Settings.new(schema)
    ours = {"/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/%s/" % n for n in ("thoth", "thoth-speak")}
    keys.set_strv("custom-keybindings", [p for p in keys.get_strv("custom-keybindings") if p not in ours])
    Gio.Settings.sync()
PY
  echo "Thoth removed."; exit 0
fi
missing=""
python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' 2>/dev/null || missing="$missing python3-gi gir1.2-gtk-3.0"
python3 -c 'import ctypes.util, sys; sys.exit(0 if ctypes.util.find_library("pulse-simple") else 1)' || missing="$missing libpulse0"
if [ -n "$missing" ]; then echo "Thoth needs:$missing  (sudo apt install$missing)"; exit 1; fi
[ "$1" = "--check" ] && exit 0
rm -rf "$lib" && mkdir -p "$lib" "$bin" "$share/applications" "$share/icons/hicolor/scalable/apps"
cp -R "$src/cicada" "$src/lproj" "$src/bin" "$lib/"
[ -f "$src/sample.wav" ] && cp "$src/sample.wav" "$lib/"
for d in models lib; do [ -d "$src/$d" ] && cp -R "$src/$d" "$lib/"; done
cp "$src/thoth.svg" "$lib/"
cp "$src/VERSION" "$src/mcp-tools.json" "$lib/"
ln -sf "$lib/bin/thoth" "$bin/thoth"
sed "s|@BIN@|$lib/bin/thoth|" "$src/work._0xnullpath.thoth.desktop" > "$share/applications/work._0xnullpath.thoth.desktop"
cp "$src/thoth.svg" "$share/icons/hicolor/scalable/apps/thoth.svg"
gtk-update-icon-cache -q "$share/icons/hicolor" 2>/dev/null || true
echo "Thoth installed: open it from the app grid (Thoth)."
