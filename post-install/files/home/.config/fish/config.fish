# CachyOS fish config: greeting (fastfetch), aliases, bang-bang, notifications for long commands.
# Same as /etc/skel/.config/fish/config.fish from cachyos-fish-config.
source /usr/share/cachyos-fish-config/cachyos-config.fish

# Overrides of the CachyOS greeting go here.

# c: clear the screen and show fastfetch; the logo is 40% of the terminal width, so it grows and shrinks with the window.
function c --description 'clear and show fastfetch, logo sized to the terminal'
    set -l w (math --scale=0 "$COLUMNS * 2 / 5")
    clear && fastfetch --logo-width $w $argv
end
