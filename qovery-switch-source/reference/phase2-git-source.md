# Phase 2 — Git source

Goal: a `source.json` the API will accept, and a request body that changes nothing but the source. The steps are the same for a container, an application and a job.

## 1. Repository, branch and Dockerfile

Collect from the user, or from the repository they point at:

| Field | Example | Notes |
|---|---|---|
| `url` | `https://github.com/acme/api.git` | HTTPS URL of the repository |
| `provider` | `GITHUB` | `GITHUB`, `GITLAB` or `BITBUCKET` |
| `branch` | `main` | The branch the next deployment builds from |
| `root_path` | `/` or `/services/api` | Build context inside the repository, starting with `/` |
| `dockerfile_path` | `Dockerfile` | Relative to `root_path`: for an app and its Dockerfile in `services/api`, send `root_path` `/services/api` and `dockerfile_path` `Dockerfile` |
| `docker_target_build_stage` | `runtime` | Optional; the last stage is built when absent |

A job can also carry its Dockerfile in the request instead of the repository: write the job's own form, `{"docker": {"git_repository": {...}, "dockerfile_raw": "<Dockerfile content>"}}`. Otherwise a job's source file is written like any other kind's, and the body builder wraps it into `docker`.

When the image is built in CI today, read that CI's configuration, whatever the tool (for example `.github/workflows/*.yml`, `.gitlab-ci.yml`, `.circleci/config.yml`, `bitbucket-pipelines.yml`, a `Jenkinsfile`), to find the Dockerfile, the build context and any `--target`. Build arguments passed by CI (`--build-arg`) are not carried over by the switch. List them for the user, suggest declaring them as environment variables on the service, and check the first build's logs (Phase 4) for an `ARG` that came through empty. With no CI configuration in the repository (the image is built by hand, or by a CI the agent cannot read), ask the user for the Dockerfile path, the build context and any build arguments.

## 2. Git access

The organization must be able to read the repository:

- **Git provider connected to the organization** (for example the Qovery GitHub app): nothing else to send. The API does not say whether one is connected: ask the user, and use a token when unsure.
- **Git token**: list the organization's tokens whose `type` matches `provider`, and let the user pick one; send its id as `git_token_id`.

```bash
qovery api organization/<organizationId>/gitToken \
  | jq -r --arg p "<provider>" '.results[] | select(.type == $p) | "\(.name)  \(.id)"'
```

Show only token names and ids, never values. The API checks before saving that the token belongs to the organization, that it can read the repository, and that the Dockerfile exists on the branch. A failed check changes nothing (see [errors.md](errors.md)).

Write the source file:

```json
{"git_repository": {"url": "https://github.com/acme/api.git", "provider": "GITHUB", "branch": "main",
                    "root_path": "/", "dockerfile_path": "Dockerfile", "git_token_id": "<uuid or omit>"}}
```

## 3. Build settings (optional)

A Git service gets build settings with the cluster's defaults. Only send them when the user needs more than the defaults, for example a long build:

```json
{"timeout_max_sec": 3600, "cpu_max_in_milli": 4000, "ram_max_in_gib": 8}
```

When sent, build settings replace all six values (`timeout_max_sec`, `cpu_max_in_milli`, `ram_max_in_gib`, `ephemeral_storage_in_gib`, `disable_buildkit_cache`, `skip_git_submodules`): a value left out falls back to its default, not to the current one. The API checks them against the cluster's builder limits.

## 4. Build the request body

First ask how new commits should reach the service, and note both answers:

- **Deploy on push** (`auto_deploy`): Qovery deploys every push to the service's branch, from the moment the switch is saved: a push before the Phase 4 deploy builds and deploys that commit. Suggest it unless a CI must run tests before each deploy: then leave it off, and CI deploys the tested commit (Phase 4.4).
- **Previews** (`auto_preview`): when the environment has preview environments turned on, this service's preview copy builds the pull request's branch; off, the copy stays on the service's branch. A preview copy follows new commits on its pull request only with `auto_deploy` on. Previews build pull-request code with the environment's secrets: leave this off when the repository accepts pull requests from forks or outside contributors.

```bash
AUTO_DEPLOY=<true|false> AUTO_PREVIEW=<true|false> [STARTUP_TIMEOUT=<seconds>] \
  bash '__QOVERY_SKILL_DIR__/scripts/build-switch-body.sh' before.json source.json [build-settings.json] > body.json
```

The builder reads the kind from `before.json`. The body keeps every editable field of it:

- **container and application**: name, resources, instances, arguments, entrypoint, ports with their ids, volumes with their ids, health checks, autoscaling, label and annotation groups;
- **job**: name, resources, restart and duration limits, port, health checks, schedule (cron expression, timezone and arguments, or the lifecycle events), label and annotation groups.

It adds `source`, sets `auto_deploy` and `auto_preview` to the user's answers (false when unset), and leaves out the flat fields: the image fields of a container, and the flat Git fields of an application. An application's `startup_timeout` comes from `STARTUP_TIMEOUT`. The builder refuses a KEDA job, a job without `dockerfile_path` or `dockerfile_raw`, and `AUTO_DEPLOY=true` on an application with an image source. Do not hand-edit the body to remove fields.

Move on to Phase 3.
