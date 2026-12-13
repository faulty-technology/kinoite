#!/bin/bash
set -ouex pipefail

# radiance: Qwen3.8 and Qwen4 on StillDeadcode's standalone radiance engine (C++/HIP, no vLLM). A
# hand-started LLM stack beside lemonade, vLLM and LLaMA-Factory, on :8005. Six units serve
# the same port with different models, and any one can be started. The five Qwen3.8 units share
# the model id Qwen3.8; radiance-qwen4 answers as Qwen4-35B-A3B:
#   radiance         27B MXFP4 with a merged DFlash2 drafter: AMD's post-training quant (Quark with
#                    AWQ), byte for byte, not a 4-bit-trained model. Engine 1.17.0.
#   radiance-fp8     27B FP8 with the same drafter. Engine 1.17.0.
#   radiance-flash   Flash Next, the 177B MoE: 4-bit experts, int8 trunk, MTP drafting. Engine 1.17.0.
#   radiance-flash2  Flash Next as IQR-V4 on engine 2.9.0; 2.x refuses the 1.17.0 units' files.
#   radiance-iq8     27B as IQ8R, a rotated int8 trunk with an int8 DFlash2 drafter. Engine 2.2.0.
#   radiance-qwen4   Qwen4-35B-A3B, a MoE, as IQ8R with a merged DFlash2 drafter. Engine 2.9.0.
# They conflict, so starting one stops the others. 1.17.0 takes its settings as flags; 2.x reads
# one YAML file, written to /etc/radiance/<unit>.yaml and mounted where the engine is told to read
# it; 2.5.0 is the first that loads Qwen4. Why this engine replaced the patched-vLLM stack:
# docs/decisions/2026-10-18-radiance-engine-over-vllm-radiance.md. The 1.17.0 units compared:
# docs/runs/2026-11-07-radiance-1170-code-fp8-vs-mxfp4.md, docs/runs/2026-11-08-radiance-1170-flash-next.md.
command -v podman >/dev/null || { echo "radiance.sh: missing podman" >&2; exit 1; }

IMAGE=docker.io/stilldeadcode/radiance@sha256:c2acbaa373c89272ec47a22befa1cf04d2ddf1de51c2baf534f5273e517f7100
IMAGE2=docker.io/stilldeadcode/radiance@sha256:a70008971617b615ab01cca61d856003160b52c1d73866b0b88420af634cefa2
IMAGE3=docker.io/stilldeadcode/radiance@sha256:cd312e7a25a0b4f2d1e7a56c3a456d9eab5ba96baf088077af081227213c58ca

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
# Written after a full-file check, so later starts skip hashing 19–122 GB.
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

UNITS=(radiance radiance-fp8 radiance-flash radiance-flash2 radiance-iq8 radiance-qwen4)

# Sampling and reasoning defaults, shared by every unit, match the stack this replaced: a request
# that names its own wins. The Qwen3.8 template takes low, medium and xhigh; the 2.x units carry
# the reasoning lines in their shape, since Qwen4's template takes another set.
SHARED_FLAGS='--temp 0.7 --top-p 0.95 --top-k 20 \
    --reasoning-effort medium --reasoning-effort-map high=xhigh,max=xhigh,minimal=low'
SHARED_YAML='    temp: 0.7
    top-p: 0.95
    top-k: 20'
REASONING38='    reasoning-effort: medium
    reasoning-effort-map: {high: xhigh, max: xhigh, minimal: low}'

# write_unit <unit> <model> <image> <repo> <rev> <sha256> <size> <shape> [<file> [<id>]]
# <shape> is the model's own settings: flags for $IMAGE, YAML lines of its model entry for the 2.x
# images. <file> is the .rad's stem when it is not the repo's name. <id> is the model id the
# unit answers to, Qwen3.8 unless given: the Qwen3.8 units share it, so a client switches between
# them by starting another.
write_unit() {
    local unit=$1 model=$2 image=$3 repo=$4 rev=$5 sha=$6 size=$7 shape=$8 name=${9:-$4} id=${10:-Qwen3.8}
    local others=() u config='' exec
    for u in "${UNITS[@]}"; do [ "$u" = "$unit" ] || others+=("$u.service"); done

    if [ "$image" != "$IMAGE" ]; then
        cat > "/etc/radiance/$unit.yaml" << YAMLEOF
server:
  host: 127.0.0.1
  port: 8005
models:
  $id:
    model: /models/$name.rad
$shape
$SHARED_YAML
YAMLEOF
        config="Volume=/etc/radiance/$unit.yaml:/etc/radiance/radiance.yaml:ro"
        exec='--config /etc/radiance/radiance.yaml'
    else
        exec="--model /models/$name.rad --served-model-name $id \\
    --host 127.0.0.1 --port 8005 \\
    $shape \\
    $SHARED_FLAGS"
    fi

    cat > "/etc/containers/systemd/users/$unit.container" << QUADLETEOF
[Unit]
Description=radiance $model (radiance engine, dual R9700)
Documentation=https://codeberg.org/StillDeadcode/radiance
Documentation=file:///usr/share/kinoite/radiance.md

# Every unit wants both cards whole and the same port.
Conflicts=${others[*]}

# Bounds a restart loop: a start that fails for a durable reason (fetch, load) would otherwise
# retry every RestartSec forever.
StartLimitIntervalSec=1h
StartLimitBurst=3

[Container]
Image=$image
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
$config

Exec=$exec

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
ExecStartPre=/bin/sh -c 'podman image exists $image || podman pull $image'

ExecStartPre=/usr/libexec/kinoite-radiance-prepare %h/.local/share/models/radiance-engine $repo $rev $sha $name

# No [Install] — hand-started on purpose.
QUADLETEOF
}

# The 27B shape: both cards, the checkpoint's full window, 8 sequences, fp8 KV, an 8 GiB host tier
# for the prefix cache. --checkpoint-slots is left at auto, which sizes the snapshot store by
# --max-num-seqs. Evidence: docs/runs/2026-10-18-radiance-engine-181.md.
DENSE='--tp 2 --max-model-len 262144 --max-num-seqs 8 --kv-cache-dtype fp8 --prefix-cache-mib 8192'

# Flash Next's shape is the model card's command as measured: the routed experts do not fit both
# cards, so the hottest stay in VRAM and the rest stream from a 12 GiB pinned host pool, and the
# 47.7 GiB n-gram table is read from disk. 200K is the card's serving window. --tp-wire wht6 makes
# the cross-card all-reduce a lossy 6-bit payload. Evidence: docs/runs/2026-11-08-radiance-1170-flash-next.md.
FLASH='--tp 2 --tp-wire wht6 --max-model-len 200000 --max-num-seqs 8 --kv-cache-dtype fp8 --placement expert_tiered --host-pool-mib 12288 --gpu-headroom-mib 96 --num-speculative-tokens 3 --max-num-batched-tokens 2048 --ngram-placement disk'

# The same shape in 2.x keys. 2.x has no fp8 KV cache, so it is the int8 one. gpu-headroom-mib
# moved under memory: and 96 MiB is its default, so it is not repeated. prefix-cache-mib gives the
# prefix cache a 4 GiB host tier.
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
'"$REASONING38"

# The 27B shape in 2.x keys, as measured: int8 KV, and an 8448 MiB host tier for the prefix cache.
# Evidence: docs/runs/2026-11-18-radiance-210-iqr-vs-1170-mxfp4.md.
DENSE2='    tp: 2
    max-model-len: 262144
    max-num-seqs: 8
    kv-cache-dtype: i8
    prefix-cache-mib: 8448
'"$REASONING38"

# Qwen4-35B-A3B: the model card's settings, with the 19 GiB n-gram table read from disk rather
# than pinned in host RAM, which the engine picks on its own, and a 300,000-token window in place
# of the card's 200,000. kv-cache-dtype is left at the engine's default, bf16, in place of the
# card's i8: full-precision K and V at twice the bytes a token, so the pool holds about half the
# tokens. The checkpoint's own is 1,048,576; 300,000 leaves a client that compacts
# near 262,144 its whole output budget. Its template takes low, high and
# xhigh and defaults to high itself, so the unit sets no default: a server default is an effort
# the template sees on every request, and it refuses enable_thinking false beside one. medium,
# the other units' default, is mapped to high. Evidence:
# docs/runs/2026-12-04-radiance-250-qwen4-trial.md, docs/runs/2026-12-06-radiance-260-qwen4.md.
QWEN4='    tp: 2
    max-model-len: 300000
    max-num-seqs: 16
    checkpoint-slots: 32
    ngram-placement: disk
    reasoning-effort-map: {medium: high, max: xhigh, minimal: low}'

write_unit radiance 'Qwen3.8 27B-MXFP4' "$IMAGE" qwen3.8-27b-mxfp4 \
    60bd4139f335205fbc120e5534329c30b691af0e \
    a4908940c568f5f9dd24e88f46aefe9ac2ae07dfec023a2eaa1d14dcaa3df4f8 "19 GB" "$DENSE"
write_unit radiance-fp8 'Qwen3.8 27B-FP8' "$IMAGE" qwen3.8-27b-fp8 \
    edd43fda378af6b3b5e8981b6e936145be9608fd \
    626ab844a8b45ddd5fcbb7b093700a73ed0fe0a7913a27e0eea6e72fb3f6cb1d "31 GB" "$DENSE"
write_unit radiance-flash 'Qwen3.8 Flash-Next' "$IMAGE" qwen3.8-next-flash-fp8-iq4r-moe \
    8267a67384583f6be309981baf878b09ff900a9a \
    0af5e96244e80c21ac8edca1719dae49b8a201b94a2f3994c3e24026ceaa4d20 "122 GB" "$FLASH"
write_unit radiance-flash2 'Qwen3.8 Flash-Next-IQR-V4' "$IMAGE3" qwen3.8-next-flash-iqr-v4 \
    679c943216e5a33da5f458b5da378586219e874b \
    25aff8c950f4b823bc8b77c8184ed48827cb47058ffce08ae2c83b12e021fea0 "122 GB" "$FLASH2"
write_unit radiance-iq8 'Qwen3.8 27B-IQ8R' "$IMAGE2" qwen3.8-27b-iq8r-dflash \
    c127a34140e4cbc5c7c1a1925810f323b3f10920 \
    9388f4c0d1a050b1254f5a9c0e47b7fbf753248792a29b5072f9698957badfcc "31 GB" "$DENSE2"
write_unit radiance-qwen4 Qwen4-35B-A3B-IQ8R "$IMAGE3" qwen4-35b-a3b-iq8r-rtn \
    7e3f4bfd8a54687af4be6066ee30508b51b7e84b \
    0d1e5635e201971665c6e304e85fe039d8a2bbbe8d857a19f70318e9b0428494 "58 GB" "$QWEN4" \
    qwen4-35b-a3b-iq8r-df2 Qwen4-35B-A3B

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
