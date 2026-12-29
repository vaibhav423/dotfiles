#!/usr/bin/env bash

# Prevent duplicate launches: only the first parallel invocation proceeds.
lock_file="$XDG_RUNTIME_DIR/waybar-launch.lock"
exec 200>$lock_file
flock -n 200 || exit 0

killall waybar || true
pkill waybar || true
sleep 0.5

theme_dir="$HOME/.config/waybar/themes/my-waybar-theme"

# Toggle Waybar modules according to ML4W settings
_toggle_module() {
    local module_name=$1
    local settings_file=$2
    local value=$(cat "$settings_file")
    local file="$theme_dir/config"
    if [ "$value" == "True" ]; then
        search_string=" \"$module_name\""
        if ! grep -qF "$search_string" "$file"; then
            sed -i "s| //\"$module_name\"| \"$module_name\"|g" "$file"
        fi
    else
        search_string=" //\"$module_name\""
        if ! grep -qF "$search_string" "$file"; then
            sed -i "s| \"$module_name\"| //\"$module_name\"|g" "$file"
        fi
    fi
}

_toggle_module "custom/appmenu" "$HOME/.config/hypr/scripts/settings/waybar_appmenu.sh"
_toggle_module "wlr/taskbar" "$HOME/.config/hypr/scripts/settings/waybar_taskbar.sh"
_toggle_module "group/quicklinks" "$HOME/.config/hypr/scripts/settings/waybar_quicklinks.sh"
_toggle_module "hyprland/window" "$HOME/.config/hypr/scripts/settings/waybar_window.sh"
_toggle_module "network" "$HOME/.config/hypr/scripts/settings/waybar_network.sh"
_toggle_module "tray" "$HOME/.config/hypr/scripts/settings/waybar_systray.sh"

if [ ! -f "$HOME/.config/hypr/scripts/settings/waybar-disabled" ]; then
    HYPRLAND_SIGNATURE=$(hyprctl instances -j | jq -r '.[0].instance')
    HYPRLAND_INSTANCE_SIGNATURE="$HYPRLAND_SIGNATURE" waybar -c "$theme_dir/config" -s "$theme_dir/style.css" &
else
    echo ":: Waybar disabled"
fi

flock -u 200
exec 200>&-
