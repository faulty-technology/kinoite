#!/bin/bash
set -ouex pipefail

# Shell commands for the homelab repo's cluster tooling (flux, flux-status, k9s) and kinoite-help.
# The tools themselves are pinned podman images run by scripts in a checkout of the homelab repo at
# ~/Source/homelab, so the image ships only the aliases, and only where that checkout exists.
install -D -m 0644 /ctx/profiles/base/kinoite-homelab.sh /etc/profile.d/kinoite-homelab.sh
bash -n /etc/profile.d/kinoite-homelab.sh
