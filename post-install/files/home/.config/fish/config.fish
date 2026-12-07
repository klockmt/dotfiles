# CachyOS fish config: greeting (fastfetch), aliases, bang-bang, notifications for long commands.
# Same as /etc/skel/.config/fish/config.fish from cachyos-fish-config.
source /usr/share/cachyos-fish-config/cachyos-config.fish

# Overrides of the CachyOS greeting go here.

# One frame edge for the fastfetch config: top carries a label, bottom is plain. Width is the total columns.
function __ff_frame
    set -l mode $argv[1]
    set -l width $argv[2]
    set -l label $argv[3]
    set -l esc '\\u001b[90m'
    set -l inner (math --scale=0 "$width - 2")
    if test $inner -lt 0
        set inner 0
    end
    if test $mode = top
        set -l lab " $label "
        set -l rest (math --scale=0 "$inner - "(string length -- $lab))
        if test $rest -lt 0
            set rest 0
        end
        set -l left (math --scale=0 "$rest / 2")
        set -l right (math --scale=0 "$rest - $left")
        set -l ldash (string repeat -n $left '─')
        set -l rdash (string repeat -n $right '─')
        printf '%s┌%s%s%s┐\n' $esc "$ldash" $lab "$rdash"
    else
        set -l bdash (string repeat -n $inner '─')
        printf '%s└%s┘\n' $esc "$bdash"
    end
end

# Shows fastfetch with the frames built from the terminal width. The logo is always 40 columns.
# The config keeps @HW_TOP@-style placeholders; this fills them in a temporary copy on each run.
function __ff_run
    set -l logo 40
    set -l text (math --scale=0 "$COLUMNS - $logo - 12")
    set -l content (string collect < ~/.config/fastfetch/config.jsonc)
    set content (string replace -a '@HW_TOP@' (__ff_frame top $text Hardware) -- $content)
    set content (string replace -a '@HW_BOTTOM@' (__ff_frame bottom $text) -- $content)
    set content (string replace -a '@SW_TOP@' (__ff_frame top $text Software) -- $content)
    set content (string replace -a '@SW_BOTTOM@' (__ff_frame bottom $text) -- $content)
    set -l cfg (mktemp --suffix=.jsonc)
    printf '%s\n' $content > $cfg
    fastfetch -c $cfg --logo-width $logo $argv
    rm -f $cfg
end

# c: clear the screen and show fastfetch.
function c --description 'clear and show fastfetch, sized to the terminal'
    clear
    __ff_run
end

# Login greeting (replaces the CachyOS one) uses the same frames, so no placeholders show.
function fish_greeting
    __ff_run
end
