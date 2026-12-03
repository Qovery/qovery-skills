# Phase 1 — Context

Goal: know exactly which service to switch, its kind, what it runs today, and whether anything outside the API manages it.

## 1. Authenticate and check the CLI

Follow [auth.md](auth.md). Prefer `qovery api <path>`: it uses the CLI session, so no token reaches the shell. With `curl`, send the token inline and the skill's User-Agent header on every call.

The switch is applied by the CLI, so check it before anything else:

```bash
qovery service switch-source --help | grep -e '--auto-deploy'
```

No output, or an unknown command: the installed CLI cannot choose auto-deploy and previews in a switch. Ask the user to update it (`qovery upgrade`, or their package manager), check again, and stop before any write while the flag is missing. Never fall back to a hand-written API request.

## 2. Find the service and its kind

- **Console URL given**: extract the organization, project, environment and service IDs as described in [console-url-detection.md](console-url-detection.md). The URL is the same for every kind: that file shows how to read the kind from the service id.
- **Names given**: list them with the CLI (`qovery service list` in the right context) or walk the API: `organization/{organizationId}/project` → `project/{projectId}/environment` → `environment/{environmentId}/application`, `/container` or `/job`.
- Confirm the service's name, kind and environment with the user before going further, even when a Console URL gave every ID: the switch rewrites the service. Services in different environments often share a name.

| Kind | Read it with | Command flag |
|---|---|---|
| Application | `qovery api application/<id>` | `--application` |
| Container | `qovery api container/<id>` | `--container` |
| Cronjob | `qovery api job/<id>`, `job_type` is `CRON` | `--cronjob` |
| Lifecycle job | `qovery api job/<id>`, `job_type` is `LIFECYCLE` | `--lifecycle` |

Helm, Terraform and database services have no image or Git build to switch between: explain that the switch is not available for them and stop.

The command finds the organization, the project, the environment and the service by **name** and takes the first match. Read the four names from the API, and check that no other organization the user can see, no other project of the organization, no other environment of the project and no other service of that kind in the environment has the same name. When two share a name, stop: the command could switch the wrong service. Tell the user to rename one first.

## 3. Read and save the current state

```bash
qovery api <service path> > before.json    # application/<id>, container/<id> or job/<id>
```

Keep `before.json` for the whole journey: Phase 2 reads the stored values from it and Phase 3 compares against it. Then report, from the response:

- the current source: `source.image` (registry, image, tag), or the Git source (repository, branch, root path, Dockerfile) in `source.git_repository` for an application or a container, in `source.docker` for a job;
- an application or a container whose response has no `source` key at all: the API predates source switching for that kind. Stop and tell the user the switch is not available on their Qovery instance yet;
- the volumes (`storage`) of an application or a container: the command keeps them, with their data;
- `auto_deploy` and `auto_preview`: their meaning follows the source (Phase 4.4), so the user chooses both again on a switch (Phase 2.4, or Phase 5 for an image);
- a job whose `source.docker.dockerfile_raw` is set: its Dockerfile is stored in Qovery, not in the repository. The command only reads a Dockerfile from the repository, so a switch loses the stored one and `before.json` holds the only copy: say so in the plan, and expect the kept-fields check to list it after a Git-to-Git update.

If the service already has the source the user asked for, say so and stop. A Git service that should only change branch or repository stays a Git-to-Git update: same Phase 2 and 3, with the new repository or branch.

## 4. Check what else manages the service

Ask the user, and check what you can:

- **Terraform** (`qovery_application`, `qovery_container` or `qovery_job` resource): a switch made outside Terraform is overwritten or refused at the next `terraform apply` unless the Terraform configuration declares the same source. Recommend switching in the Terraform configuration instead, with a provider version whose resource can declare the new source (for `qovery_container`, a `source` block). If the provider in use cannot, warn that an apply sends the old source back (on a Git container, the image fields, which the API refuses); agree on a plan before switching.
- **CI that deploys new image tags** (for example a CI job calling the deploy endpoint with `image_tag`, or a registry webhook): after a switch to Git these calls are refused, because a Git service builds its own image. Phase 4 replaces them with a deploy by commit. After a switch to an image, a CI step that deploys a commit is refused the same way: Phase 5 replaces it with a deploy by tag.
- **Qovery CLI or Console versions** that do not know the new source yet (a Git container, an application on an image) show the service with its old kind of source. Ask the user to update them before editing the service there.

Move on to Phase 2 (to Git) or Phase 5 (to an image).
