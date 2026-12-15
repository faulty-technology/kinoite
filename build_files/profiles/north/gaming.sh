#!/bin/bash
set -ouex pipefail

. "$(cd "$(dirname "$0")/../../scripts" && pwd)/lib/common.sh"

# Lean gaming core. Emulators, Lutris, Heroic, Bottles etc. are still added
# as-needed via Flatpak or distrobox — kept out of the image on purpose.
#
# steam lives in rpmfusion-nonfree (set up by the shared rpmfusion.sh) and pulls
# in i686 multilib deps. gamescope / gamemode / mangohud are in the Fedora repos.
install_pkgs steam gamescope gamemode mangohud protontricks

### 32-bit VA-API for Proton (must follow steam, which drags in the i686 stack)
# steam is an i686 package, so 32-bit titles use the i686 mesa drivers. Give
# them the same VA-API driver codecs.sh installed for the 64-bit side.
dnf5 install -y mesa-va-drivers-freeworld.i686
record_pkgs mesa-va-drivers-freeworld

### umu-launcher — Proton for non-Steam games
# Not in Fedora. Bazzite's COPR also ships patched mesa/kernel/gamescope, so
# includepkgs keeps it from swapping ours out mid-transaction.
add_copr bazzite-org-bazzite bazzite-org/bazzite E4DB8E8133162B62768D15E7B23E39ED92D38861 'umu-launcher*'

install_pkgs umu-launcher

### Proton-GE
# Version, hash and URL live in ge-proton.env. A tarball the build workflow
# prefetched into build_files/downloads/ is used when present; otherwise it is
# downloaded here. Either way it must match the pinned sha512. Steam merges
# ~/.steam/root/compatibilitytools.d, so ProtonUp-Qt still works for newer
# builds without a rebuild.
. "$(dirname "$0")/ge-proton.env"
GE_PREFETCHED="$(dirname "$0")/../../downloads/${GE_VERSION}.tar.gz"

if [ -f "$GE_PREFETCHED" ]; then
    GE_TARBALL="$GE_PREFETCHED"
else
    GE_TARBALL=/tmp/ge-proton.tar.gz
    curl -fsSL --retry 6 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 600 \
        -o "$GE_TARBALL" "$GE_URL"
fi

echo "${GE_SHA512}  ${GE_TARBALL}" | sha512sum -c -

mkdir -p /usr/share/steam/compatibilitytools.d
tar -xf "$GE_TARBALL" -C /usr/share/steam/compatibilitytools.d/
rm -f /tmp/ge-proton.tar.gz

test -d "/usr/share/steam/compatibilitytools.d/${GE_VERSION}" || {
    echo "gaming.sh: ${GE_VERSION} did not extract as expected" >&2
    exit 1
}

# Split lock detection off: costs some Proton titles ~10x frame rate.
# docs/runs/2026-09-05-build-comment-consolidation.md#split-lock-detection-cost
# bootc merges every kargs.d entry (10-amdgpu, 20-sensors, 30-gaming).
mkdir -p /usr/lib/bootc/kargs.d
cat > /usr/lib/bootc/kargs.d/30-gaming.toml << 'EOF'
kargs = ["split_lock_detect=off"]
match-architectures = ["x86_64"]
EOF
