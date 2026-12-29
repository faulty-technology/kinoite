---
type: How-To
title: "Manage secrets with SOPS on the NUC (superseded)"
description: "Superseded: SOPS+age was retired 2026-12-15 and the age private key destroyed. Cluster secrets are now sourced by External Secrets Operator from the 1Password homelab vault."
---

# Manage secrets with SOPS on the NUC — superseded

This runbook documented SOPS+age in-git encryption for the NUC: secrets
encrypted in the homelab repo against one age key, decrypted at apply
time by Flux's kustomize-controller from `flux-system/sops-age`.

**That model is retired.** SOPS was removed from the homelab repo on
2026-12-15 (change `migrate-secrets-to-1password`) and the age private
key was destroyed (confirmed 2026-12-29, change `retire-sops-age-key`).
Historical SOPS ciphertext in git history is now permanently
undecryptable. Do not follow any procedure from the previous version of
this page.

Current model: cluster secrets are sourced at reconcile time by
External Secrets Operator from the dedicated 1Password `homelab` vault
(`onepassword-homelab` SecretStore per consumer namespace). See:

- `homelab/knowledge/architecture/secrets.md` — the secrets model, history,
  and rotation/DR notes.
- `homelab/openspec/changes/archive/migrate-secrets-to-1password/` — the
  migration that replaced SOPS.