#!/bin/bash
set -ouex pipefail

# Shell entry points for the homelab repo's cluster tooling. The tools themselves are pinned
# podman images run by scripts in a checkout of the homelab repo at ~/Source/homelab, so the
# image ships only the alias, and only where that checkout exists.
cat > /etc/profile.d/kinoite-homelab.sh << 'PROFILEEOF'
# `flux` runs the homelab repo's pinned flux CLI (~/Source/homelab/scripts/flux) against
# ~/.kube/nuc.yaml. Regular login accounts with that checkout only.
if [ -n "${BASH_VERSION:-}" ] && [ "$(id -u)" -ge 1000 ] && [ "$(id -u)" -lt 60000 ] \
    && [ -x "$HOME/Source/homelab/scripts/flux" ]; then
    alias flux="$HOME/Source/homelab/scripts/flux"
fi
PROFILEEOF
sh -n /etc/profile.d/kinoite-homelab.sh
