# Phase 2 — Git source

Goal: a value for every Git flag of `qovery service switch-source`, and the user's choice for auto-deploy and previews.

## 1. Repository, branch and Dockerfile

Collect from the user, or from the repository they point at:

| Flag | Example | Notes |
|---|---|---|
| `--git-repository` | `https://github.com/acme/api.git` | HTTPS URL of the repository |
| `--git-provider` | `GITHUB` | `GITHUB`, `GITLAB` or `BITBUCKET`. Read from the URL for `github.com`, `gitlab.com` and `bitbucket.org`; give it for any other host |
| `--git-branch` | `main` | The branch the next deployment builds from |
| `--git-root-path` | `/` or `/services/api` | Build context inside the repository, starting with `/` |
| `--dockerfile-path` | `Dockerfile` | Relative to the root path: for an app and its Dockerfile in `services/api`, give `--git-root-path /services/api` and `--dockerfile-path Dockerfile` |

Give the branch, the root path and the Dockerfile path every time, also on a Git-to-Git update that changes only one of them: a flag left out falls back to the command's default (the repository's default branch, `/`, `Dockerfile`), not to the value stored in `before.json`.

When the image is built in CI today, read that CI's configuration, whatever the tool (for example `.github/workflows/*.yml`, `.gitlab-ci.yml`, `.circleci/config.yml`, `bitbucket-pipelines.yml`, a `Jenkinsfile`), to find the Dockerfile, the build context and any `--target`. Build arguments passed by CI (`--build-arg`) are not carried over by the switch. List them for the user, suggest declaring them as environment variables on the service, and check the first build's logs (Phase 4) for an `ARG` that came through empty. With no CI configuration in the repository (the image is built by hand, or by a CI the agent cannot read), ask the user for the Dockerfile path, the build context and any build arguments.

## 2. Git access

The organization must be able to read the repository:

- **Git provider connected to the organization** (for example the Qovery GitHub app): nothing else to give. The API does not say whether one is connected: ask the user, and use a token when unsure.
- **Git token**: list the organization's tokens whose `type` matches the provider, and let the user pick one; give its id as `--git-token-id`. A service already on Git keeps its stored token when the provider stays the same and the flag is left out.

```bash
qovery api organization/<organizationId>/gitToken \
  | jq -r --arg p "<provider>" '.results[] | select(.type == $p) | "\(.name)  \(.id)"'
```

Show only token names and ids, never values. The API checks before saving that the token belongs to the organization, that it can read the repository, and that the Dockerfile exists on the branch. A failed check changes nothing (see [errors.md](errors.md)).

## 3. Target build stage and build settings

The command has no flag for a Docker target build stage, nor for build settings (builder timeout, CPU, memory). A service switched to Git builds the **last stage** of its Dockerfile with the cluster's default build settings. When the CI builds with `--target`, or the build needs more than the defaults (a long build, for example), say so before the plan and agree on what to do:

- **Application or job**: after the switch and before the first deploy, the user sets them in the Console, in the service's settings (General for the target build stage, Build settings for the builder).
- **Container**: the Console has no setting for them. The stage to run must be the last one of the Dockerfile, and the build must fit the defaults. Otherwise stop: the switch would build another image than the CI does today.

On a Git-to-Git update (another branch or repository), read `build_settings` and `docker_target_build_stage` in `before.json` **before the plan**: the command sends neither. A stored target build stage is not sent again, so the next build runs the last stage; the kept-fields check (Phase 3) only tells it after the write. When one is stored, say so in the plan and apply the same rule as above: an application or a job gets it set again in the Console before the deploy, a container stops here.

## 4. Auto-deploy, previews and the command

First ask how new commits should reach the service, and note both answers:

- **Deploy on push** (`--auto-deploy`): Qovery deploys every push to the service's branch, from the moment the switch is saved: a push before the Phase 4 deploy builds and deploys that commit. Suggest it unless a CI must run tests before each deploy: then leave it off, and CI deploys the tested commit (Phase 4.4).
- **Previews** (`--auto-preview`): when the environment has preview environments turned on, this service's preview copy builds the pull request's branch; off, the copy stays on the service's branch. A preview copy follows new commits on its pull request only with auto-deploy on. Previews build pull-request code with the environment's secrets: leave this off when the repository accepts pull requests from forks or outside contributors.

Give both in the command, on or off, with `=`: `--auto-deploy=true`, `--auto-preview=false`. Written as `--auto-preview false`, the value is read as a separate argument and the command refuses it. A flag left out keeps the stored value: on a switch between an image and Git that value was chosen for the other source, so with no answer from the user give `=false`.

Write the command, with the names read in Phase 1 and the kind's flag (`--application`, `--container`, `--cronjob` or `--lifecycle`):

```bash
qovery service switch-source --organization '<organization>' --project '<project>' --environment '<environment>' \
  --container '<name>' \
  --git-repository 'https://github.com/acme/api.git' --git-branch 'main' \
  --git-root-path '/' --dockerfile-path 'Dockerfile' [--git-provider GITLAB] [--git-token-id '<uuid>'] \
  --auto-deploy=<true|false> --auto-preview=<true|false>
```

Leave out `--deploy` and `--watch`: the deployment is its own step, with its own confirmation (Phase 4). The command sends the stored service back (name, resources, instances, ports and volumes with their ids, health checks, autoscaling, a job's schedule) and changes only the source and the two triggers. It leaves out label and annotation groups and ephemeral storage, which the API keeps when they are not sent; the kept-fields check (Phase 3) compares them too. Do not run it yet.

Move on to Phase 3.
