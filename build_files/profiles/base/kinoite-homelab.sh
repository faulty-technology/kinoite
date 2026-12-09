# Custom shell commands for the laptop: the homelab repo's cluster tools, and kinoite-help to list
# what is custom here. kinoite-help lists every line of the form "# help: NAME - TEXT" in this
# file and in ~/.bashrc.d/distrobox/*.sh. Distroboxes source this file from /run/host.
if [ -n "${BASH_VERSION:-}" ] && [ "$(id -u)" -ge 1000 ] && [ "$(id -u)" -lt 60000 ]; then
    _kinoite_homelab=$HOME/Source/homelab/scripts
    # help: flux - the homelab repo's pinned flux CLI, against ~/.kube/nuc.yaml
    [ -x "$_kinoite_homelab/flux" ] && alias flux="$_kinoite_homelab/flux"
    # help: flux-status - one-shot Flux overview, not-Ready objects first; exits 1 if any
    [ -x "$_kinoite_homelab/flux-status" ] && alias flux-status="$_kinoite_homelab/flux-status"
    # help: k9s - k9s with Flux hotkeys; the first run builds localhost/homelab-k9s
    [ -x "$_kinoite_homelab/k9s" ] && alias k9s="$_kinoite_homelab/k9s"
    unset _kinoite_homelab

    # help: kinoite-help - list the custom commands on the host image and in the distroboxes
    kinoite-help() {
        local etc=/etc here=host f files=() box
        if [ -n "${CONTAINER_ID:-}" ]; then etc=/run/host/etc; here="distrobox $CONTAINER_ID"; fi
        _kinoite_help_list() {
            sed -n 's/^[[:space:]]*# help: \([^ ]*\) - \(.*\)$/\1\t\2/p' "$@" 2>/dev/null |
                while IFS=$'\t' read -r name text; do printf '  %-16s %s\n' "$name" "$text"; done
        }
        echo "You are on: $here"
        echo
        for f in "$etc"/profile.d/kinoite-*.sh; do [ -r "$f" ] && files+=("$f"); done
        if [ ${#files[@]} -gt 0 ]; then
            echo "Host image (${etc}/profile.d/kinoite-*.sh):"
            _kinoite_help_list "${files[@]}"
        else
            echo "Host image: none yet; this list is from the copy this shell loaded:"
            _kinoite_help_list "${BASH_SOURCE[0]}"
        fi
        box=$HOME/.bashrc.d/distrobox
        if [ -r "$box/all.sh" ]; then
            echo
            echo "Every distrobox ($box/all.sh):"
            _kinoite_help_list "$box/all.sh"
        fi
        for f in "$box"/*.sh; do
            case ${f##*/} in 0.sh|all.sh) continue ;; esac
            [ -r "$f" ] || continue
            echo
            echo "Distrobox ${f##*/}$( [ "${f##*/}" = "${CONTAINER_ID:-}.sh" ] && echo ' (this one)'):"
            _kinoite_help_list "$f" | grep . || echo "  (no help entries)"
        done
        unset -f _kinoite_help_list
    }
fi
