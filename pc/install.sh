#!/usr/bin/env bash
# Install the pc profile: symlink configs into ~/.config, link shell files,
# and set up the libvirt + wallpaper helper links.
# Safe to run again.
set -euo pipefail

PC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CFG="$HOME/.config"
mkdir -p "$CFG"

# Link a file or directory, refusing to nest inside a real directory.
link() {
    local src="$1" dst="$2"
    if [ -e "$dst" ] && [ ! -L "$dst" ]; then
        echo "warning: $dst exists and is not a symlink, skipped"
        return 0
    fi
    ln -sfn "$src" "$dst"
}

# --- ~/.config -----------------------------------------------------------------
for name in foot gtk-3.0 gtk-4.0 hypr kitty matugen nvim ohmyposh qt6ct rofi \
            swaync systemd tmux tridactyl waybar waypaper wlogout xsettingsd yazi zshrc; do
    link "$PC/config/$name" "$CFG/$name"
done
link "$PC/personal" "$CFG/personal"

# --- home files ----------------------------------------------------------------
link "$PC/.zshrc"     "$HOME/.zshrc"
link "$PC/.gtkrc-2.0" "$HOME/.gtkrc-2.0"
link "$PC/.Xresources" "$HOME/.Xresources"

# --- waypaper shims ------------------------------------------------------------
# waypaper only knows swww/hyprpaper/etc. This system runs awww, so these
# shims route waypaper's swww calls to the existing awww daemon.
sudo ln -sfn "$PC/scripts/swww"        /usr/local/bin/swww
sudo ln -sfn "$PC/scripts/swww-daemon" /usr/local/bin/swww-daemon

# --- libvirt -------------------------------------------------------------------
# The libvirt configs live in the repo; libvirt needs them at /etc/libvirt
# and requires its hook scripts to be owned by root.
if [ -d /etc/libvirt ]; then
    for d in qemu hooks; do
        dst="/etc/libvirt/$d"
        if [ -L "$dst" ]; then
            sudo rm -f "$dst"
        elif [ -d "$dst" ]; then
            sudo rmdir "$dst" 2>/dev/null || {
                echo "warning: $dst is not empty, skipped"
                continue
            }
        elif [ -e "$dst" ]; then
            echo "warning: $dst exists, skipped"
            continue
        fi
        sudo ln -s "$PC/libvirt/$d" "$dst"
    done
    sudo chown -R root:root "$PC/libvirt/hooks"
    sudo chmod 755 "$PC/libvirt/hooks" "$PC/libvirt/hooks/qemu"
    sudo find "$PC/libvirt/hooks/qemu.d" -type f -exec chmod 755 {} \;
fi

echo
echo "Done. Reload with:"
echo "  hyprctl reload"
echo "  ~/.config/waybar/launch.sh"
