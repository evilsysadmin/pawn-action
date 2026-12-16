# Event-driven staging

The standard notification and routing logic lives in
[ShadowOps Infra](https://github.com/evilsysadmin/shadowops-infra/blob/main/docs/game-staging-notification.md).
This repository only subscribes to completion of the Godot/Web CI workflow
and calls the reviewed pinned Infra reusable workflow. Do not copy the shared
publisher or routing logic back into the game. Change the pin after Infra
review and CI; the exact shared candidate is tracked by Infra #1079.

The approved dispatch credential is passed as `SHADOWOPS_INFRA_ACTIONS_TOKEN`;
its availability and Actions-write scope on Infra must be confirmed. No new
cloud credentials. Set `SHADOWOPS_STAGING_AUTO_RELEASE=disabled` to suspend the
automatic signal. Existing Infra manual release and protected verification
remain available. Notification success is not a deployment receipt.
