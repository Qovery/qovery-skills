---
description: Switch a Qovery application, container or job between a registry image and a Git build, in place
---

Switch an existing Qovery application, container, cronjob or lifecycle job between a registry image
and a Git repository that Qovery builds, in either direction, without recreating the service.

If arguments are provided, use them as context:
- `$ARGUMENTS` — service name, Qovery Console URL, and optionally the target repository or image

Follow the qovery-switch-source skill: read the service, confirm the plan with its exact
`qovery service switch-source` command and apply the switch. Then, to Git: deploy a commit and set up deploy on
push, with Qovery auto-deploy or a CI job. To an image: deploy the image and set up the CI step that deploys each new tag.

Current branch: !`git branch --show-current 2>/dev/null || echo "unknown"`
Git remote: !`git remote get-url origin 2>/dev/null || echo "unknown"`
