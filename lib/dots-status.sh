#!/usr/bin/env bash
# Status logic shared by bin/dots and the systemd timer. Sourced, never run.
# Every function here only reads: no sudo, no pacman transaction, no fetch.

DOTS="${DOTS:-$HOME/dots}"
DOTS_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/dots"

# Tracked files the running system rewrites by itself. They stay in git on
# purpose — lazy-lock.json pins plugin versions so both machines match — but
# they must not make the bar report "uncommitted changes" every time a plugin
# updates, or the indicator stops meaning anything.
DOTS_SELF_WRITING=(
    dotfiles/nvim/lazy-lock.json
)

# Files theme/apply.sh generates into tracked paths. They are derived from the
# palette, so discarding them loses nothing — which is what lets `dots sync`
# clear them before pulling. Without that, two machines on different themes can
# never fast-forward: every one of these differs, permanently.
DOTS_GENERATED=(
    dotfiles/hypr/colours.lua
    dotfiles/hypr/hyprlock.conf
    dotfiles/foot/foot.ini
    dotfiles/quickshell/Colours.qml
    dotfiles/mako/config
    dotfiles/tmux/colours.conf
    dotfiles/nvim/lua/theme.lua
    dotfiles/zathura/zathurarc
)

# Packages whose upgrade means the running system no longer matches what is on
# disk. The 18 Sep upgrade here bumped amd-ucode, linux-firmware and mesa and
# would have reported nothing under a linux/nvidia/systemd-only list.
# The || true matters: grep exits 1 when nothing matches, and this runs inside
# a command substitution under set -euo pipefail, so an empty result would kill
# the upgrade rather than report "nothing worth rebooting for".
# Whether the running system still matches what is on disk.
#
# Derived from the system itself, not remembered. The old answer was a
# before/after comparison inside cmd_upgrade, so it existed only for the few
# seconds that command was running: look away and nothing ever mentioned it
# again. Worse, the run that printed it was frequently the one that ended
# immediately afterwards, so the single notice was also the last thing it said.
#
# A watched package whose install date is later than the boot time has not been
# loaded by the running kernel or init. That is true whenever it is asked,
# survives every session, and a reboot clears it without anything having to be
# reset — there is no marker to go stale or get out of step.
dots_reboot_pending() {
    local btime name ver desc when out=()
    btime=$(awk '/^btime/{print $2; exit}' /proc/stat 2>/dev/null || true)
    [ -n "$btime" ] || return 0
    while read -r name ver; do
        [ -n "${name:-}" ] || continue
        desc="/var/lib/pacman/local/$name-$ver/desc"
        [ -r "$desc" ] || continue
        when=$(awk '/^%INSTALLDATE%/{getline; print; exit}' "$desc" 2>/dev/null || true)
        [ -n "$when" ] || continue
        if [ "$when" -gt "$btime" ]; then
            out+=("$name $ver")
        fi
    done < <(dots_reboot_watch)
    if [ ${#out[@]} -gt 0 ]; then
        printf '%s\n' "${out[@]}"
    fi
    return 0
}

dots_reboot_watch() {
    pacman -Q 2>/dev/null | grep -E \
        '^(linux|linux-lts|linux-zen|linux-hardened|linux-firmware[^ ]*|nvidia[^ ]*|systemd|amd-ucode|intel-ucode|mesa|aquamarine) ' \
        || true
}

# Read package lists exactly as install.sh does: unquoted $(cat), so every
# whitespace-separated word is a package name. Keeps this check honest for
# lists that put several packages on one line, as desktop.txt does.
dots_words() {
    cat "$@" 2>/dev/null | tr -s '[:space:]' '\n' | grep -v '^$' | sort -u
}

dots_host() { cat /etc/hostname; }

# Everything this repo declares for this machine, plus what hardware.sh
# installed for the hardware it found (recorded in the cache, because
# re-deriving it would mean re-running detection).
#
# aur.txt counts here too: a package can move from the AUR into a repo —
# tauon-music-box did — and it is still declared, not drift.
dots_declared() {
    {
        dots_words "$DOTS"/packages/{base,desktop,system,dev,aur}.txt \
                   "$DOTS/hosts/$(dots_host)/packages.txt"
        sort -u "$DOTS_CACHE/hardware-pkgs" 2>/dev/null
    } | sort -u
}

# Explicitly installed, from a repo, declared nowhere: installed by hand and
# never written down. This is the number that should be zero.
dots_drift() {
    comm -23 <(pacman -Qqen | sort -u) <(dots_declared)
}

# The same question for foreign (AUR) packages, which pacman -Qqen never sees.
# yay bootstraps itself in install.sh, so it is legitimately in no list.
dots_aur_drift() {
    comm -23 <(pacman -Qqem | sort -u) \
             <({ dots_words "$DOTS/packages/aur.txt"
                 printf 'yay-bin\nyay-bin-debug\n'; } | sort -u)
}

# "behind<TAB>ahead" against the tracked upstream. Reports the last fetch
# rather than fetching, so it is cheap and safe to call as often as you like.
# Ahead matters: a `dots add` whose push failed leaves commits here, and the
# next pull --ff-only will refuse until they are dealt with.
dots_behind_ahead() {
    git -C "$DOTS" rev-list --count --left-right '@{u}...HEAD' 2>/dev/null \
        || printf '0\t0\n'
}

# Two different questions, deliberately two functions.
#
# dots_dirty is "is there anything I should be nagged about?" — it drops the
# self-writing files, so a plugin update does not light the bar indicator.
#
# dots_dirty_all is "is there anything that will stop a fast-forward?" — it
# drops nothing, because git does not care why a file is modified. Using the
# first for the second means sync hits a raw git error on exactly the files it
# claimed to have handled.
#
# Untracked files differ the same way. They never block a fast-forward, so
# dots_dirty_all leaves them out; but a new file nobody committed never reaches
# the other machine, and with nothing lighting the bar it stays local forever
# (an nvim plugin/ file did, for a week). So dots_dirty counts them. Generated
# per-machine files are in .gitignore and stay quiet.
dots_dirty_all() {
    git -C "$DOTS" status --porcelain --untracked-files=no 2>/dev/null | cut -c4-
}

dots_dirty() {
    { dots_dirty_all
      git -C "$DOTS" ls-files --others --exclude-standard 2>/dev/null
    } | while read -r f; do
        for skip in "${DOTS_SELF_WRITING[@]}"; do
            [ "$f" = "$skip" ] && continue 2
        done
        printf '%s\n' "$f"
    done
}

# The theme this machine chose. Per-machine by design: it is not repo state,
# and a difference between machines is not drift.
dots_theme() {
    cat "$HOME/.config/current-theme" 2>/dev/null || echo unknown
}

# --- your own apps ---------------------------------------------------------
# Built in private repos and installed from their GitHub releases by
# `dots apps`. See apps/list for the format.
DOTS_APPS_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/dots/apps"

# "name kind repo asset id restart..." per app, comments and blanks dropped.
dots_apps() {
    grep -vE '^[[:space:]]*(#|$)' "$DOTS/apps/list" 2>/dev/null || true
}

# Whether app $2 (its id) of kind $1 is installed here at all.
#   flatpak  the Flatpak application id, installed --user
#   bundle   the command the tarball's bin/ puts in ~/.local/bin
dots_app_present() {
    case "$1" in
        flatpak) flatpak info --user "$2" >/dev/null 2>&1 ;;
        bundle)  [ -x "$HOME/.local/bin/$2" ] ;;
        dir)     [ -x "$HOME/.local/share/$2/$2" ] ;;
        go)      [ -x "${GOPATH:-$HOME/go}/bin/$2" ] ;;
        *)       return 1 ;;
    esac
}

# The release tag dots last installed here, or nothing.
dots_app_installed_tag() {
    cat "$DOTS_APPS_STATE/$1" 2>/dev/null || true
}

# Apps with a newer release than the one installed here, or not installed at
# all. Reads the latest tags `dots status --fetch` left in the cache, so it
# never touches the network itself.
dots_app_updates() {
    local name kind repo asset id _ latest have
    while read -r name kind repo asset id _; do
        latest=$(awk -v n="$name" '$1 == n { print $2 }' "$DOTS_CACHE/apps-latest" 2>/dev/null)
        [ -n "$latest" ] || continue
        if ! dots_app_present "$kind" "$id"; then
            echo "$name (not installed)"
            continue
        fi
        have=$(dots_app_installed_tag "$name")
        [ "$have" = "$latest" ] || echo "$name ${have:-unknown} → $latest"
    done < <(dots_apps)
    return 0
}

# Apps whose running copy is older than the installed one: updated underneath
# a window that is still open. Asked of flatpak rather than remembered, like
# the reboot check — it clears itself the moment the app is restarted, and it
# also catches an update installed by hand. `flatpak ps` gives a 12-character
# prefix of the commit the instance started from.
dots_app_restart() {
    local name kind repo asset id _ running installed
    while read -r name kind repo asset id _; do
        if [ "$kind" != flatpak ]; then
            # A bundle is replaced on disk, so a copy still running from the
            # old one runs a deleted executable.
            local pid
            for pid in $(pgrep -x "$id" 2>/dev/null); do
                case "$(readlink "/proc/$pid/exe" 2>/dev/null)" in
                    *" (deleted)") echo "$name"; break ;;
                esac
            done
            continue
        fi
        running=$(flatpak ps --columns=application,commit 2>/dev/null \
                  | awk -v a="$id" '$1 == a { print $2; exit }')
        [ -n "$running" ] || continue
        installed=$(flatpak info --user --show-commit "$id" 2>/dev/null || true)
        [ -n "$installed" ] || continue
        case "$installed" in
            "$running"*) ;;
            *) echo "$name" ;;
        esac
    done < <(dots_apps)
    return 0
}

# Why the last release check could not run (no GitHub login, offline), or
# nothing. Written by the fetch, so a stale reason clears on the next success.
dots_apps_error() {
    cat "$DOTS_CACHE/apps-error" 2>/dev/null || true
}
