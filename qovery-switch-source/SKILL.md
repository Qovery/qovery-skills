---
name: qovery-switch-source
description: Switches an existing Qovery container, application or job (cron or lifecycle) in place between a registry image and a Git repository that Qovery builds, in either direction, keeping the same service id, name, Kubernetes resources, volumes, variables and domains. Builds the update from the live service so nothing else changes, confirms the plan, applies it through the Qovery CLI or API, deploys a chosen commit or image tag, sets up deploy on push (Qovery auto-deploy, or a CI job when tests must pass first), and verifies what was kept. Use when a user wants Qovery to build a service that was deployed from a registry image, wants to move a container, application or job from an image built in any CI (GitHub Actions, GitLab CI, CircleCI, Bitbucket Pipelines, Jenkins) to a Qovery build, wants to switch a service back to a registry image, or asks to change the source of a container, application or job without recreating it.
license: MIT
compatibility: opencode
metadata:
  audience: developers
  workflow: service-source-switch
---

# Qovery Switch Source Skill

This skill switches an existing container, application or job (cron or lifecycle) between two sources without recreating it:

- **Image**: Qovery pulls an image from a container registry (the image is built elsewhere, for example in a CI pipeline or on a laptop).
- **Git repository**: Qovery clones a repository, builds its Dockerfile on the cluster's builder, and pushes the image to the cluster's own registry. A job names this source `docker`.

| Service | `source` key | Switch endpoint | Deployed with |
|---|---|---|---|
| Container | `image` or `git_repository` | `PUT /container/{containerId}` | `git_commit_id` on Git, `{}` on an image |
| Application | `image` or `git_repository` | `PUT /application/{applicationId}` | `git_commit_id` on Git, `image_tag` on an image |
| Job (cron or lifecycle) | `image` or `docker` | `PUT /job/{jobId}` | `git_commit_id` on Git, `image_tag` on an image |

The service keeps its id, name, Kubernetes resource names, volumes and their data, environment variables and secrets, custom domains, ports and deployment stage. An application also keeps its internal host, certificates and the names of its `QOVERY_APPLICATION_` built-in variables; a job keeps its schedule and lifecycle events. Only where the image comes from changes. A switch never deploys by itself: the next deployment uses the new source.

Out of scope: Helm services, which choose their source at creation, and jobs that run on KEDA (`job_type` `KEDA`), which the body builder refuses: point the user to Settings > Source in the Console.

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
- "Change the source of my Qovery container"
- "Make Qovery build my application from GitHub instead of pulling the image from Docker Hub"
- "Run my cron job from the image in our registry instead of building it from Git"
- "Switch my lifecycle job to a Git build without recreating it"
- "Change the source of my Qovery application or job"
- `/qovery-switch-source` (slash command)

Not for creating a new service (use `qovery-deploy`), for Helm services, which choose their source at creation, or for jobs that run on KEDA.

## Workflow checklist

```
Switch Source Progress:
- [ ] Phase 1 — Context: auth, find the service (container, application or job), read its current source, Terraform check
- [ ] Phase 2 — Git source: pick the repository, branch, Dockerfile and Git access; build the body
- [ ] Phase 3 — Plan summary + USER CONFIRMATION, then apply the switch (CLI or API)
- [ ] Phase 4 — Deploy a commit or tag, verify, and set up deploy on push (auto-deploy or CI)
- [ ] Phase 5 — (when asked) switch back to a registry image
```

Run Phase 5 instead of Phases 2 to 4 when the service already builds from Git and the user wants an image.

## Apply with the CLI or with the API

The Qovery CLI v1.189.1 or later switches a service in one command. It reads the live service, keeps every other field and switches the source:

```bash
qovery service switch-source --application web --git-repository https://github.com/acme/web \
  --git-branch main --git-root-path / --dockerfile-path Dockerfile
qovery service switch-source --cronjob nightly-report \
  --image-registry docker-hub --image-name acme/report --image-tag 5.1.0
```

Do not add `--deploy` to the switch command: the deployment needs its own confirmation (Phase 4), and `--deploy` would deploy as soon as the switch is saved.

Name the service with `--application`, `--container`, `--cronjob` or `--lifecycle`, and add `--organization`, `--project` and `--environment` unless the CLI context is set. Git flags left out fall back to `--git-root-path /` and `--dockerfile-path Dockerfile`, so pass both for a Git-to-Git change.

Offer the CLI as the simple path when it covers the case:

- the stored `auto_deploy` and `auto_preview` should stay as they are: the CLI sends them back after the switch, except `auto_deploy` on an application with an image, which is always false;
- no build settings and no Dockerfile target stage are needed: the CLI has no flag for them;
- the job is a cron or lifecycle job, not a KEDA job.

Otherwise, or when the user wants the flags, build settings or target stage set, use the API path: `scripts/build-switch-body.sh`, then a PUT. Both paths start with Phase 1 and wait for the Phase 3 confirmation: the CLI writes as soon as it runs.

## Reference materials (load on demand)

| Phase | File | Purpose |
|---|---|---|
| Console URL | [reference/console-url-detection.md](reference/console-url-detection.md) | Extract IDs from a Qovery Console URL |
| Auth | [reference/auth.md](reference/auth.md) | Authentication and token handling |
| Phase 1 | [reference/phase1-context.md](reference/phase1-context.md) | Find the service, read its source, Terraform, engine and Console checks |
| Phase 2 | [reference/phase2-git-source.md](reference/phase2-git-source.md) | Repository, branch, Dockerfile, Git token, build settings, request body |
| Phase 3 | [reference/phase3-plan-and-apply.md](reference/phase3-plan-and-apply.md) | Plan template, confirmation gate, CLI or PUT, checks after the switch |
| Phase 4 | [reference/phase4-deploy-and-ci.md](reference/phase4-deploy-and-ci.md) | Deploy at a commit or tag per kind, verify, deploy on push: auto-deploy webhook or CI templates |
| Phase 5 | [reference/phase5-switch-to-image.md](reference/phase5-switch-to-image.md) | Switch back to a registry image and deploy, per kind |
| Errors | [reference/errors.md](reference/errors.md) | API errors during a switch or deploy, per kind, and the fix for each |

## Rules that protect the service

- **Never send a partial update.** `PUT` on a container, an application or a job replaces the whole service: a port or volume missing from the body is removed, and a removed volume loses its data. Always build the body with `scripts/build-switch-body.sh` from a fresh GET of the service.
- **Confirm before writing.** Show the Phase 3 plan and wait for an explicit yes before the PUT or the CLI command, again before any deployment, and before writing any file into the user's repository.
- **Keep the before and after.** Save the GET response before the switch and compare it with the one after, using `scripts/check-kept-fields.sh` with the same `AUTO_DEPLOY` and `AUTO_PREVIEW` as the body. Report any difference instead of retrying.
- **Send `source` alone, without the flat fields.** A container takes no flat `registry_id`, `image_name` and `tag` with it; an application takes no flat `git_repository`, `dockerfile_path`, `docker_target_build_stage` or `build_settings` with an image, and a Git change sent both ways is refused (see [reference/errors.md](reference/errors.md)). The body builder sends only `source`.
- **Auto-deploy and previews are the user's choice on a switch.** A switch between Git and an image resets both flags unless the body sends them, and their meaning follows the source: on Git, `auto_deploy` deploys every push to the branch and `auto_preview` builds pull requests in preview environments; on an image, `auto_deploy` deploys a new tag of the image. Ask in Phase 2 (Phase 5 for an image), pass the answers to `build-switch-body.sh`, and show them in the plan.
- **An application on an image never auto-deploys.** The API refuses `auto_deploy: true` there, and nothing redeploys the application on a new tag: a CI deploys it by `image_tag`.
- **An application's `startup_timeout` is not in the GET response.** Ask whether it differs from the default of 30 seconds and pass it as `STARTUP_TIMEOUT` to the body builder; an update without it can reset it.

## Quick reference

### Scripts (run in place, from the installed skill directory)

```bash
# Body for the switch: keeps every editable field of the service, adds the new source and the chosen flags.
# The kind (container, application, job) is read from the GET response.
AUTO_DEPLOY=<true|false> AUTO_PREVIEW=<true|false> [STARTUP_TIMEOUT=<seconds>] \
  bash '__QOVERY_SKILL_DIR__/scripts/build-switch-body.sh' service.json source.json [build-settings.json] > body.json

# After the switch: prints any kept field that changed, and flags that differ from the ones the body sent
AUTO_DEPLOY=<true|false> AUTO_PREVIEW=<true|false> \
  bash '__QOVERY_SKILL_DIR__/scripts/check-kept-fields.sh' before.json after.json
```

### API endpoints

`<path>` is `container/{containerId}`, `application/{applicationId}` or `job/{jobId}`.

```
# Base URL: https://api.qovery.com   Prefer `qovery api <path>`; with curl add the User-Agent header above.
GET    /<path>                                           Current config, `source`, running image
PUT    /<path>                                           Switch: body from build-switch-body.sh
POST   /<path>/deploy                                    {"git_commit_id": "<sha>"} on Git; on an image {} (container) or {"image_tag": "<tag>"} (application, job)
GET    /<path>/status                                    Deployment progress
GET    /organization/{organizationId}/gitToken           Git tokens the organization can use
GET    /organization/{organizationId}/containerRegistry  Registries for a switch back to an image
GET    /service/{serviceId}/gitWebhookStatus             Auto-deploy on Git: is the provider webhook ACTIVE?
POST   /service/{serviceId}/gitWebhook/sync              Create or repair that webhook
```

### Request shapes

The source file has the same shape for a container, an application and a job; the body builder wraps a job's repository-Dockerfile source into `docker`. A job whose Dockerfile is sent inline uses its own form, `{"docker": {"git_repository": {...}, "dockerfile_raw": "<Dockerfile content>"}}`.

```json
{"git_repository": {"url": "https://github.com/acme/api.git", "branch": "main", "root_path": "/",
                    "provider": "GITHUB", "git_token_id": "<optional>", "dockerfile_path": "Dockerfile"}}
{"image": {"registry_id": "<registry uuid>", "image_name": "acme/api", "tag": "1.4.2"}}
```

### What the GET response tells you

- `source.image` or `source.git_repository` (a job: `source.image` or `source.docker`): the current source. A response without `source` comes from an API that predates source switching: stop, the switch is not available there (Phase 1).
- `service_type` (and `job_type` on a job: `CRON`, `LIFECYCLE` or `KEDA`): the kind of service.
- Container: `registry`, `image_name`, `tag` hold the image it runs. On a Git source they hold the previous image until the first build, then the build in the cluster's registry. After a switch to an image they show the new image at once, before it is deployed.
- Application: `git_repository`, `build_mode`, `dockerfile_path`, `docker_target_build_stage` and `build_settings` are returned only on a Git source.
- Job: `source.docker` holds `git_repository`, `dockerfile_path`, `dockerfile_raw` and `docker_target_build_stage`; `schedule` holds the cron expression and timezone, or the lifecycle events.
- `source.git_repository.deployed_commit_id` (a job: `source.docker.git_repository.deployed_commit_id`): the commit the next deployment builds when no `git_commit_id` is sent.
- `build_settings`: present on a Git source of a container, an application or a job.
- Not reliable yet on a container: `source.git_repository.git_token_name` can be null (take the name from the token list), `deployed_commit_date` is when the source was saved, and the contributor and tag read `TAGS_NOT_IMPLEMENTED`. Use `deployed_commit_id`.

## Reference links

- Qovery API reference: https://www.qovery.com/docs/api-reference/introduction
- Qovery CLI: https://www.qovery.com/docs/cli/commands/overview
