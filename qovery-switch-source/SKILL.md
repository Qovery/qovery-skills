---
name: qovery-switch-source
description: Switches an existing Qovery application, container, cronjob or lifecycle job in place between a registry image and a Git repository that Qovery builds, in either direction, keeping the same service id, name, Kubernetes resources, volumes, variables and domains. Reads the live service, confirms a plan that lists the exact command, applies it with the Qovery CLI (`qovery service switch-source`) so nothing else changes, deploys a chosen commit or image, sets up deploy on push (Qovery auto-deploy, or a CI job when tests must pass first), and verifies what was kept. Use when a user wants Qovery to build a service that was deployed from a registry image, wants to move a service from an image built in any CI (GitHub Actions, GitLab CI, CircleCI, Bitbucket Pipelines, Jenkins) to a Qovery build, wants an application or a job to run a registry image instead of a Git build, wants to switch a service back, or asks to change a service's source without recreating it.
license: MIT
compatibility: opencode
metadata:
  audience: developers
  workflow: container-source-switch
---

# Qovery Switch Source Skill

This skill switches an existing application, container, cronjob or lifecycle job between two sources without recreating it:

- **Image**: Qovery pulls an image from a container registry (the image is built elsewhere, for example in a CI pipeline or on a laptop).
- **Git repository**: Qovery clones a repository, builds its Dockerfile on the cluster's builder, and pushes the image to the cluster's own registry.

The service keeps its id, name, Kubernetes resource names, volumes and their data, environment variables and secrets, custom domains, ports and deployment stage. Only where the image comes from changes. A switch never deploys by itself: the next deployment uses the new source.

One command applies the switch for every kind, `qovery service switch-source`: the CLI reads the stored service and sends it back with the new source.

## Usage Tracking

At each new launch, start one anonymous run before authentication or other work,
even when the user is already signed in:

```bash
bash '__QOVERY_SKILL_DIR__/scripts/track-skill-usage.sh' start qovery-switch-source
```

Retain the returned absolute **state-file path** in the journey context across
shell calls, steps and resumptions. The file holds the run/anonymous UUIDs,
original timestamp and private correlation proof; never read it into the prompt,
print its contents, or retain tokens, AI responses or CLI cache contents.
The helper requires macOS, Linux or WSL with Bash and curl. The installer supplies a verified native Rust binary;
neither Rust nor Python needs to be installed. Native Windows is unsupported.
No path is returned for opt-out, development installs, an unavailable tracking binary or an
unsupported skill: continue normally. The root router `qovery` is excluded by the
backend name contract; downstream `qovery-*` skills track their own executions.

For a retry or resumed journey, use `resume STATE_PATH` to retry the anonymous
start only, never `start` again. To retry association, call `associate` again with
the retained state path and the explicitly selected organization UUID.
After login and **explicit organization selection/creation**, run:

```bash
bash '__QOVERY_SKILL_DIR__/scripts/track-skill-usage.sh' associate 'STATE_PATH' --organization 'ORGANIZATION_UUID'
```

Replace those placeholders with the retained path and selected UUID. Already
signed-in users follow the same start → associate order. Do not guess the first
organization returned by an API. The helper obtains a Bearer session internally;
API/policy/machine tokens cannot associate a run with a person. Association means
identity and organization are known, not that deployment succeeded.
One run has one immutable account/organization association. On an account or
organization change, end the old journey and start a **new execution**; never
reattach the old run or change IDs to bypass a conflict.

Requests run in the background with bounded deadlines. Network failures remain
queued with backoff; `resume` retries anonymous starts, while `associate` also
rechecks the current account and selected organization before retrying association.
Keep the path on interruption. At journey completion, use `cleanup STATE_PATH`
only after queued requests are no longer needed; explicit cleanup discards pending
requests too. State is private, limited to 100 runs and pruned after 30 days on
subsequent launches. Set `QOVERY_SKILLS_NO_TRACKING=1` before any command to prevent
helper state creation and sends, including pending retries. It does not remove
User-Agent headers from other API calls or disable server audit logs.
`cleanup` still removes state.
`QOVERY_SKILLS_TRACKING_DEBUG=1` prints safe statuses without request data or secrets.
Never call the legacy tracking endpoint as a fallback.

> **API rule:** send this exact `User-Agent` header on **every** `curl` call to `api.qovery.com`, spelled out in full each time — a shell variable set in one command is gone by the next one:
>
> ```
> -H "User-Agent: QoverySkill/qovery-switch-source (version:__QOVERY_SKILLS_VERSION__; https://github.com/Qovery/qovery-skills)"
> ```

## Organization preset

After authentication, once the member has chosen or confirmed the organization, apply your
organization's skill preset before doing the task: read `reference/org-preset.md` and follow it. It can turn this skill off,
replace it, or add the team's instructions and context. If no preset applies, or it cannot be read,
continue with this skill as published.

## When to Use This Skill

Trigger phrases:
- "Make Qovery build my container from GitHub instead of pulling the image from ECR"
- "We build our images in CI and push them to a registry, can Qovery build this service instead?"
- "Switch my container service to a Git build without recreating it"
- "Switch this container back to a Docker Hub image"
- "Our CI builds the image now: make this application pull it from ECR instead of building from Git"
- "Run my nightly cronjob from the registry image, not from the repository"
- "Change the source of my Qovery service"
- `/qovery-switch-source` (slash command)

Not for creating a new service (use `qovery-deploy`), nor for Helm, Terraform and database services: they have no image or Git build to switch between.

## Workflow checklist

```
Switch Source Progress:
- [ ] Phase 1 — Context: auth, CLI check, find the service and its kind, read its current source, Terraform check
- [ ] Phase 2 — Git source: pick the repository, branch, Dockerfile and Git access; write the command
- [ ] Phase 3 — Plan summary with the exact command + USER CONFIRMATION, then apply the switch
- [ ] Phase 4 — Deploy a commit, verify, and set up deploy on push (auto-deploy or CI)
- [ ] Phase 5 — (when asked) switch to a registry image
```

Run Phase 5 instead of Phases 2 to 4 when the service builds from Git and the user wants an image.

## Reference materials (load on demand)

| Phase | File | Purpose |
|---|---|---|
| Console URL | [reference/console-url-detection.md](reference/console-url-detection.md) | Extract IDs from a Qovery Console URL |
| Auth | [reference/auth.md](reference/auth.md) | Authentication and token handling |
| Phase 1 | [reference/phase1-context.md](reference/phase1-context.md) | CLI check, find the service and its kind, read its source, Terraform and Console checks |
| Phase 2 | [reference/phase2-git-source.md](reference/phase2-git-source.md) | Repository, branch, Dockerfile, Git token, auto-deploy and previews, the switch command |
| Phase 3 | [reference/phase3-plan-and-apply.md](reference/phase3-plan-and-apply.md) | Plan template, confirmation gate, the command, checks after the switch |
| Phase 4 | [reference/phase4-deploy-and-ci.md](reference/phase4-deploy-and-ci.md) | Deploy at a commit, verify, deploy on push: auto-deploy webhook or CI templates |
| Phase 5 | [reference/phase5-switch-to-image.md](reference/phase5-switch-to-image.md) | Switch to a registry image and deploy |
| Errors | [reference/errors.md](reference/errors.md) | Command and API errors during a switch or deploy, and the fix for each |

## Rules that protect the service

- **One write path: `qovery service switch-source`.** An edit through the API replaces the whole service, so never switch with a hand-written request: the command sends the stored service back with its new source. It must list `--auto-deploy` in its `--help` (Phase 1); when it does not, ask the user to update the CLI and stop before any write.
- **Confirm before writing.** Show the Phase 3 plan, with the exact command, and wait for an explicit yes before running it, again before any deployment, and before writing any file into the user's repository.
- **Keep the before and after.** Save the GET response before the switch and compare it with the one after, using `scripts/check-kept-fields.sh` with the same `AUTO_DEPLOY` and `AUTO_PREVIEW` as the command's flags. Report any difference instead of retrying.
- **Auto-deploy and previews are the user's choice on a switch.** Their meaning follows the source: on Git, `auto_deploy` deploys every push to the branch and `auto_preview` builds pull requests in preview environments; on an image, `auto_deploy` deploys a new tag of the image. A flag left out keeps its stored value, which then means something else. Ask in Phase 2 (Phase 5 for an image), give both answers to the command as `--auto-deploy=<true|false>` and `--auto-preview=<true|false>` (the value needs the `=`), and show them in the plan.
- **An application on an image never has auto-deploy on.** The API refuses it, and the command refuses `--auto-deploy` there before any API call. Give `--auto-deploy=false`: a new tag is deployed from CI (Phase 5).

## Quick reference

### Service kinds

| Kind | Command flag | `<service path>` in the API | Git source in the GET response |
|---|---|---|---|
| Application | `--application` | `application/{id}` | `source.git_repository` |
| Container | `--container` | `container/{id}` | `source.git_repository` |
| Cronjob | `--cronjob` | `job/{id}` (`job_type` is `CRON`) | `source.docker` |
| Lifecycle job | `--lifecycle` | `job/{id}` (`job_type` is `LIFECYCLE`) | `source.docker` |

An image source is `source.image` for every kind.

### Commands

```bash
# Phase 1: the installed CLI must list the trigger flags
qovery service switch-source --help | grep -e '--auto-deploy'

# To Git. Give the branch, root path and Dockerfile path every time: one left out falls back to the
# command's default (the repository's default branch, `/`, `Dockerfile`), not to the stored value
qovery service switch-source --organization '<organization>' --project '<project>' --environment '<environment>' \
  --<application|container|cronjob|lifecycle> '<name>' \
  --git-repository '<url>' --git-branch '<branch>' --git-root-path '<path>' --dockerfile-path '<path>' \
  [--git-provider <GITHUB|GITLAB|BITBUCKET>] [--git-token-id <id>] \
  --auto-deploy=<true|false> --auto-preview=<true|false>

# To an image
qovery service switch-source --organization '<organization>' --project '<project>' --environment '<environment>' \
  --<application|container|cronjob|lifecycle> '<name>' \
  --image-registry '<registry name or id>' --image-name '<image>' --image-tag '<tag>' \
  --auto-deploy=<true|false> --auto-preview=<true|false>

# After the switch (runs in place, from the installed skill directory): prints any kept setting that
# changed, and triggers that differ from the ones the command gave
AUTO_DEPLOY=<true|false> AUTO_PREVIEW=<true|false> \
  bash '__QOVERY_SKILL_DIR__/scripts/check-kept-fields.sh' before.json after.json
```

### API endpoints (reads and deployments)

```
# Base URL: https://api.qovery.com   Prefer `qovery api <path>`; with curl add the User-Agent header above.
GET    /<service path>                                   Current config and `source`
POST   /<service path>/deploy                            {"git_commit_id": "<sha>"} on a Git source, {} on an image
GET    /<service path>/status                            Deployment progress
GET    /environment/{environmentId}/statuses             The kind of a service id: applications, containers, jobs
GET    /organization/{organizationId}/gitToken           Git tokens the organization can use
GET    /organization/{organizationId}/containerRegistry  Registries for a switch to an image
GET    /service/{serviceId}/gitWebhookStatus             Auto-deploy on Git: is the provider webhook ACTIVE?
POST   /service/{serviceId}/gitWebhook/sync              Create or repair that webhook
```

### What the GET response tells you

- `source.image`, or the Git source of the kind (table above): the current source. An application or a container without `source` comes from an API that predates source switching for that kind: stop, the switch is not available there (Phase 1).
- `deployed_commit_id`, in `source.git_repository` (`source.docker.git_repository` on a job): the commit the next deployment builds when no `git_commit_id` is sent.
- `build_settings`: present only on a Git source. So are an application's flat `git_repository`, `build_mode` and `dockerfile_path`.
- Container only, `registry`, `image_name`, `tag`: the image the container runs. On a Git source they hold the previous image until the first build, then the build in the cluster's registry. After a switch to an image they show the new image at once, before it is deployed.
- Not reliable yet on a container: `source.git_repository.git_token_name` can be null (take the name from the token list), `deployed_commit_date` is when the source was saved, and the contributor and tag read `TAGS_NOT_IMPLEMENTED`. Use `deployed_commit_id`.

## Reference links

- Qovery API reference: https://www.qovery.com/docs/api-reference/introduction
- Qovery CLI: https://www.qovery.com/docs/cli/commands/overview
