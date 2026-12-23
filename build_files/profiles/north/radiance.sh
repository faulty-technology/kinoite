#!/bin/bash
set -ouex pipefail

# radiance: StillDeadcode's standalone radiance engine (C++/HIP, no vLLM). A hand-started LLM stack
# beside lemonade, vLLM and LLaMA-Factory, on :8005. Four units serve the same port with different
# models, and any one can be started:
#   radiance-flash2  Qwen3.8 Flash Next, the 177B MoE, as IQR-V4 with MTP drafting. Model id Qwen3.8.
#   radiance-iq8     Qwen3.8 27B as IQ8R, a rotated int8 trunk with an int8 DFlash2 drafter. Qwen3.8.
#   radiance-qwen4   Qwen4-35B-A3B, a MoE, as IQ8R with a merged DFlash2 drafter. Qwen4-35B-A3B.
#   radiance-nano    NemoChonk-Nano-95B-A7B (Mistral 5 Nano), a MoE, as IQ8R with native MXFP4
#                    experts and its own MTP draft head. NemoChonk-Nano-95B-A7B.
# They conflict, so starting one stops the others. Every unit runs the one pinned engine image:
# a model that needs a newer engine moves them all. Why one pin, and why the 1.17.0 units went:
# docs/decisions/2026-12-21-one-radiance-engine-pin.md. Why this engine replaced the patched-vLLM
# stack: docs/decisions/2026-10-18-radiance-engine-over-vllm-radiance.md.
# The engine reads one YAML file, written to /etc/radiance/<unit>.yaml and mounted where it is
# told to read it.
command -v podman >/dev/null || { echo "radiance.sh: missing podman" >&2; exit 1; }

# radiance 2.13.0. Its image runs as uid 65532, not root, so the mounted model files and YAML have to
# be world-readable.
IMAGE=docker.io/stilldeadcode/radiance@sha256:0e00ca2f8243da7e35f79df0eb0a57f76e0d1370034456f96bfada9d5ca0c328

### 1. Host-side prepare
install -D -m 0755 /dev/stdin /usr/libexec/kinoite-radiance-prepare << 'PREPAREEOF'
#!/bin/bash
# ExecStartPre of the radiance units, on the host. Makes sure the pinned .rad container is on disk,
# downloading it when missing and checking its sha256 once. <repo> is the Hugging Face repo under
# StillDeadcode; <file> is the .rad's stem, and the repo's name when left out. Fails closed: the
# server cannot run without it.
set -euo pipefail

usage="usage: kinoite-radiance-prepare <models-dir> <repo> <rev> <sha256> [<file>]"
models=${1:?$usage}
repo=${2:?$usage}
rev=${3:?$usage}
sha=${4:?$usage}
name=${5:-$repo}
rad=$models/$name.rad
# Written after a full-file check, so later starts skip hashing 31–122 GB.
ok=$rad.sha256-ok

if [ -r "$rad" ] && [ "$(cat "$ok" 2>/dev/null)" = "$sha" ]; then
    echo "kinoite-radiance-prepare: $name present"
    exit 0
fi

mkdir -p "$models"
rm -f "$ok"
# A file already in place may be this revision without its marker; hash it before fetching.
if [ -r "$rad" ] && [ "$(sha256sum "$rad" | cut -c1-64)" = "$sha" ]; then
    echo "$sha" > "$ok"
    echo "kinoite-radiance-prepare: $name present, checked"
    exit 0
fi
# Fetched beside the old file, which stays in place until the new one checks out. The .part is
# per revision, so a resumed download never appends to another revision's bytes.
part=$rad.$rev.part
echo "kinoite-radiance-prepare: fetching $name"
curl -fLC - --retry 5 --retry-delay 10 -sS -o "$part" \
    "https://huggingface.co/StillDeadcode/$repo/resolve/$rev/$name.rad"
echo "kinoite-radiance-prepare: checking sha256"
got=$(sha256sum "$part" | cut -c1-64)
if [ "$got" != "$sha" ]; then
    echo "kinoite-radiance-prepare: sha256 $got, expected $sha; removing the download" >&2
    rm -f "$part"
    exit 1
fi
mv -f "$part" "$rad"
echo "$sha" > "$ok"
PREPAREEOF
bash -n /usr/libexec/kinoite-radiance-prepare

### 2. Rootless Quadlet units
# /etc/containers/systemd/users, same as the other stacks: podman 5.8.4 scans nothing else for
# rootless units.
mkdir -p /etc/containers/systemd/users /etc/radiance

UNITS=(radiance-flash2 radiance-iq8 radiance-qwen4 radiance-nano)

# Sampling and reasoning defaults for the Qwen3.8 units, matching the stack this replaced: a
# request that names its own wins. The Qwen3.8 template takes low, medium and xhigh.
QWEN38='    temp: 0.7
    top-p: 0.95
    top-k: 20
    reasoning-effort: medium
    reasoning-effort-map: {high: xhigh, max: xhigh, minimal: low}'

# write_unit <unit> <model> <repo> <rev> <sha256> <size> <shape> <id> [<file>]
# <shape> is the YAML lines of the unit's model entry. <id> is the model id the unit answers to;
# the Qwen3.8 units share one, so a client switches between them by starting another. <file> is
# the .rad's stem when it is not the repo's name.
write_unit() {
    local unit=$1 model=$2 repo=$3 rev=$4 sha=$5 size=$6 shape=$7 id=$8 name=${9:-$3}
    local others=() earlier=() u seen=''
    for u in "${UNITS[@]}"; do
        if [ "$u" = "$unit" ]; then seen=1; continue; fi
        others+=("$u.service")
        [ -n "$seen" ] || earlier+=("$u.service")
    done

    cat > "/etc/radiance/$unit.yaml" << YAMLEOF
server:
  host: 127.0.0.1
  port: 8005
models:
  $id:
    model: /models/$name.rad
$shape
YAMLEOF

    cat > "/etc/containers/systemd/users/$unit.container" << QUADLETEOF
[Unit]
Description=radiance $model (radiance engine, dual R9700)
Documentation=https://codeberg.org/StillDeadcode/radiance
Documentation=file:///usr/share/kinoite/radiance.md

# Every unit wants both cards whole and the same port.
Conflicts=${others[*]}
# Without an ordering, systemd runs the conflicting stop and this start at once, and this engine
# loads while the other still holds the cards. Ordering either way puts the stop first, so each
# pair is ordered once, by its order in UNITS, and the units form no cycle.
After=${earlier[*]}

# Bounds a restart loop: a start that fails for a durable reason (fetch, load) would otherwise
# retry every RestartSec forever.
StartLimitIntervalSec=1h
StartLimitBurst=3

[Container]
Image=$IMAGE
Pull=never
ContainerName=$unit

# Upstream's deploy/compose/common.yaml in podman terms: the GPU nodes, the host user's groups,
# no seccomp (io_uring and the ROCm runtime's NUMA calls) and no SELinux confinement, unlimited
# locked memory for the pinned host buffers, and an init for SIGTERM.
AddDevice=/dev/kfd
AddDevice=/dev/dri
GroupAdd=keep-groups
SecurityLabelDisable=true
SeccompProfile=unconfined
Ulimit=memlock=-1
RunInit=true

# Host networking as upstream, bound to loopback only; 8000 is vllm.container's. The tailnet's
# HTTPS :8005 is tailscale serve's, on the tailnet address.
Network=host

Volume=%h/.local/share/models/radiance-engine:/models:ro
Volume=/etc/radiance/$unit.yaml:/etc/radiance/radiance.yaml:ro

Exec=--config /etc/radiance/radiance.yaml

[Service]
# always, as vllm.container: an engine death exits cleanly, so on-failure would not recover it.
Restart=always
RestartSec=10

# A first start downloads the $size container before it serves.
TimeoutStartSec=7200

# Podman doesn't create missing bind-mount sources.
ExecStartPre=/usr/bin/mkdir -p %h/.local/share/models/radiance-engine

# Pre-pulled with plain \`podman pull\`: the implicit pull inside \`podman run\` is capped at 5 min
# under systemd (see vllm.sh).
ExecStartPre=/bin/sh -c 'podman image exists $IMAGE || podman pull $IMAGE'

ExecStartPre=/usr/libexec/kinoite-radiance-prepare %h/.local/share/models/radiance-engine $repo $rev $sha $name

# No [Install] — hand-started on purpose.
QUADLETEOF
}

# Flash Next: the routed experts do not fit both cards, so the hottest stay in VRAM and the rest
# stream from a 12 GiB pinned host pool, and the 47.7 GiB n-gram table is read from disk. 200K is
# the model card's serving window. tp-wire wht6 makes the cross-card all-reduce a lossy 6-bit
# payload. The KV cache is int8, and prefix-cache-mib gives the prefix cache a 4 GiB host tier.
# Evidence: docs/runs/2026-11-08-radiance-1170-flash-next.md, docs/runs/2026-11-19-radiance-210-flash-iqr-code.md.
# Drafting, upstream's speculative options for this model's MTP head (radiance docs, GUIDE §4.6):
# draft-coupling samples each draft from the head's reranked top 8, coupled to the target's draw;
# traversal verifies the coupled chain bottom-up; draft-depth adaptive stops the chain inside a
# step once its confidence falls under draft-depth-stop (0.85), so num-speculative-tokens is the
# deepest chain, not a fixed one; draft-suffix verifies what followed an earlier occurrence of the
# sequence's last tokens in its own history in place of the head's draft. Each keeps the output
# distribution; greedy rows bypass coupling and the verify modes.
# preserve_thinking false makes the chat template drop the reasoning of assistant turns before the
# latest user message; the current tool chain's reasoning stays. Unset, the template keeps every
# turn's reasoning a client sends back, and pi sends all of it.
FLASH2='    tp: 2
    tp-wire: wht6
    max-model-len: 200000
    max-num-seqs: 8
    kv-cache-dtype: i8
    placement: expert_tiered
    host-pool-mib: 12288
    prefix-cache-mib: 4096
    num-speculative-tokens: 5
    draft-coupling: on
    draft-verify: traversal
    draft-depth: adaptive
    draft-suffix: on
    max-num-batched-tokens: 2048
    ngram-placement: disk
    chat-template-kwargs: {preserve_thinking: false}
'"$QWEN38"

# The 27B: both cards, the checkpoint's full window, 8 sequences, int8 KV, and an 8448 MiB host
# tier for the prefix cache. Evidence: docs/runs/2026-11-18-radiance-210-iqr-vs-1170-mxfp4.md.
DENSE='    tp: 2
    max-model-len: 262144
    max-num-seqs: 8
    kv-cache-dtype: i8
    prefix-cache-mib: 8448
'"$QWEN38"

# Qwen4-35B-A3B: the model card's settings, with the 19 GiB n-gram table read from disk rather
# than pinned in host RAM, which the engine picks on its own, and a 300,000-token window in place
# of the card's 200,000. The KV cache is bf16 in place of the card's i8: full-precision K and V at
# twice the bytes a token, so the pool holds about half the tokens. The checkpoint's own window is
# 1,048,576; 300,000 leaves a client that compacts near 262,144 its whole output budget. Its
# template takes low, high and xhigh and defaults to high itself, so the unit sets no default: a
# server default is an effort the template sees on every request, and it refuses
# enable_thinking false beside one. medium is mapped to high. Sampling is the Qwen3.8 units'.
# Evidence: docs/runs/2026-12-04-radiance-250-qwen4-trial.md, docs/runs/2026-12-06-radiance-260-qwen4.md.
QWEN4='    tp: 2
    max-model-len: 300000
    max-num-seqs: 16
    checkpoint-slots: 32
    kv-cache-dtype: bf16
    ngram-placement: disk
    reasoning-effort-map: {medium: high, max: xhigh, minimal: low}
    temp: 0.7
    top-p: 0.95
    top-k: 20'

# NemoChonk-Nano-95B-A7B: the model card's two-card settings, unchanged. Routed experts are tiered
# between VRAM and a 6 GiB pinned host pool; the vision tower and the token embedding live in host
# RAM. The KV cache is the model's native FP8. The MTP draft head proposes up to 7 tokens, coupled
# to the target's draw, with an adaptive depth. tp-wire exact keeps the cross-card all-reduce
# lossless. Sampling is what Mistral's model card recommends; the .rad carries none, and the engine
# otherwise samples the whole vocabulary at temperature 1. No reasoning default: the template's own
# applies.
NANO='    tp: 2
    tp-wire: exact
    placement: expert_tiered
    host-pool-mib: 6144
    kv-cache-dtype: fp8
    vision-tower-placement: ram
    embedding-placement: ram
    max-model-len: 1048576
    max-num-seqs: 8
    max-num-batched-tokens: 4096
    prefill-span: 4
    prefill-span-min: 0
    prefill-span-pass: step
    prefill-span-first: on
    prefill-tail-snapshot: off
    checkpoint-dtype: bf16
    num-speculative-tokens: 7
    draft-coupling: on
    draft-verify: traversal
    draft-window: fixed
    draft-depth: adaptive
    draft-depth-stop: 0.90
    draft-depth-lag: 1
    draft-depth-load: on
    draft-depth-load-from: 4
    draft-hybrid: on
    temp: 1.0
    top-p: 1.0
    min-p: 0.005'

write_unit radiance-flash2 'Qwen3.8 Flash-Next-IQR-V4' qwen3.8-next-flash-iqr-v4 \
    679c943216e5a33da5f458b5da378586219e874b \
    25aff8c950f4b823bc8b77c8184ed48827cb47058ffce08ae2c83b12e021fea0 "122 GB" "$FLASH2" Qwen3.8
write_unit radiance-iq8 'Qwen3.8 27B-IQ8R' qwen3.8-27b-iq8r-dflash \
    c127a34140e4cbc5c7c1a1925810f323b3f10920 \
    9388f4c0d1a050b1254f5a9c0e47b7fbf753248792a29b5072f9698957badfcc "31 GB" "$DENSE" Qwen3.8
write_unit radiance-qwen4 Qwen4-35B-A3B-IQ8R qwen4-35b-a3b-iq8r-rtn \
    7e3f4bfd8a54687af4be6066ee30508b51b7e84b \
    0d1e5635e201971665c6e304e85fe039d8a2bbbe8d857a19f70318e9b0428494 "58 GB" "$QWEN4" \
    Qwen4-35B-A3B qwen4-35b-a3b-iq8r-df2
write_unit radiance-nano NemoChonk-Nano-95B-A7B-IQ8R mistral-5-nano-iq8r-rtn \
    a306a8d7d421d3bf1e27083e0341843e9950e331 \
    be890654dc21d9ca4970650c10ec5e19ca51053cc3f8bfa77937a3f72ff30073 "59 GB" "$NANO" \
    NemoChonk-Nano-95B-A7B

### 3. On-box runbook
# Source is docs/how-to/radiance.md.
install -D -m 0644 /ctx/docs/how-to/radiance.md /usr/share/kinoite/radiance.md

### 4. Gate the generated units
# Environment= under [Service] would set the variable on podman rather than in the container, and
# systemd accepts that silently.
files=()
for u in "${UNITS[@]}"; do files+=("/etc/containers/systemd/users/$u.container"); done
awk 'FNR==1{s=0} /^\[Service\]/{s=1} s && /^Environment=/{print FILENAME": Environment= under [Service] — belongs in [Container]"; bad=1} END{exit bad?1:0}' \
    "${files[@]}" \
    || { echo "radiance.sh: bad key placement in a radiance unit (see above)" >&2; exit 1; }
