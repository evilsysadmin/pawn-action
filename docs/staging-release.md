# Event-driven staging requests

Pawn Action owns its Godot build; `evilsysadmin/shadowops-infra` owns the protected
staging publisher. After a successful **push** run of `Pawn Action · Godot / Web CI`
on current `main`, the separate `staging-notify.yml` workflow requests the existing
Infra `pawn-action-private-release.yml` with `operation=release` and the exact source SHA.
A separate notification workflow preserves the existing single-job CI admission contract.

## One-time credential

Expose a dispatch credential to this repository as the Actions secret
`SHADOWOPS_INFRA_DISPATCH_TOKEN`. Reuse an approved credential if it already has
Actions: write permission restricted to `evilsysadmin/shadowops-infra`.
The source repository's ordinary GITHUB_TOKEN cannot dispatch across repositories.
A fine-grained dispatch token scoped to Infra (Actions write, metadata read) is
sufficient; never reuse an unrelated broad token or the source-read credential.
No Cloudflare, OCI, R2 or Identity credentials belong in this repository.
The notifier will fail visibly if the dispatch credential is missing.

The notification workflow uses no checkout or untrusted artifact, only trusted
push-success event metadata; PR runs, manual CI, foreign repositories, old SHAs
and disabled notifications cannot request release. A separate current-main check
rejects superseded events. Infra independently repeats admission, verifies ancestry,
serializes releases, verifies private immutable bytes, and audits the live protected
predecessor and successor. A repeated request for the same deployed release is a no-op;
a notification success is not a deployment receipt. No new publisher, first activation,
or production promotion.

Set repository variable `SHADOWOPS_STAGING_AUTO_RELEASE=disabled` to suspend
notifications. Manual recovery remains available:

```bash
gh workflow run pawn-action-private-release.yml -R evilsysadmin/shadowops-infra \
  --ref main -f operation=release -f source_sha=<exact-current-green-main-sha>
```

If release fails after a cloud mutation, inspect the existing Infra run and live
state before retrying. Do not retry blindly or bypass the protected staging gates.
