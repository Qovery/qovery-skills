# Phase 1 — Context

Goal: know exactly which service to switch, what it runs today, and whether anything outside the API manages it.

`<path>` below is `container/<containerId>`, `application/<applicationId>` or `job/<jobId>`.

## 1. Authenticate

Follow [auth.md](auth.md). Prefer `qovery api <path>`: it uses the CLI session, so no token reaches the shell. With `curl`, send the token inline and the skill's User-Agent header on every call.

## 2. Find the service

- **Console URL given**: extract the organization, project, environment and service IDs as described in [console-url-detection.md](console-url-detection.md).
- **Names given**: list them with the CLI (`qovery service list` in the right context) or walk the API: `organization/{organizationId}/project` → `project/{projectId}/environment` → `environment/{environmentId}/container`, `…/application` or `…/job`.
- Confirm the service's name, kind and environment with the user before going further, even when a Console URL gave every ID: the switch rewrites the service. Services in different environments often share a name.

Only a service of type `CONTAINER`, `APPLICATION` or `JOB` can switch source. Helm services choose their source at creation: explain that the switch is not available and stop. A job whose `job_type` is `KEDA` stops here too: its scalers cannot be rebuilt from the GET response, so point the user to Settings > Source in the Console.

## 3. Read and save the current state

```bash
qovery api <path> > before.json
```

Keep `before.json` for the whole journey: Phase 2 builds the request from it and Phase 3 compares against it. Then report, from the response:

- the kind: `service_type`, and for a job `job_type` (`CRON` or `LIFECYCLE`) with its `schedule`;
- the current source: `source.image` (registry, image, tag) or `source.git_repository` (repository, branch, root path, Dockerfile); on a job, `source.image` or `source.docker`;
- whether a response has no `source` key at all: the API predates source switching. Stop and tell the user the switch is not available on their Qovery instance yet;
- the volumes (`storage`) of a container or an application: they are kept, with their data, as long as the body keeps their `id`;
- `auto_deploy` and `auto_preview`: a switch between Git and an image resets both, unless the user turns them on (Phase 2.4, or Phase 5 for an image). Their meaning follows the source (Phase 4.4). An application on an image never auto-deploys;
- for an application: ask whether its startup timeout differs from the default of 30 seconds. The GET response does not return it, and the body builder sends it only when given `STARTUP_TIMEOUT`.

If the service already has the source the user asked for, say so and stop. A Git service that should only change branch or repository stays a Git-to-Git update: same Phase 2 and 3, with the new `git_repository`.

## 4. Check what else manages the service

Ask the user, and check what you can:

- **Terraform** (`qovery_container`, `qovery_application` or `qovery_job` resource): a switch made through the API is overwritten or refused at the next `terraform apply` unless the Terraform configuration declares the same source. Recommend switching in the Terraform configuration instead: provider version 1.12.0 or later for `qovery_application` (`source.image`) and `qovery_job` (the job source switches in place), and a version whose `qovery_container` resource supports a `source` block. With an older provider, warn that an apply sends the source the configuration declares, so it either switches the service back or is refused by the API; agree on a plan before switching.
- **CI that deploys new image tags** (for example a CI job calling the deploy endpoint with `image_tag`, or a registry webhook): after a switch to Git these calls are refused, because a Git service builds its own image. Phase 4 replaces them with a deploy by commit.
- **Qovery CLI or Console versions** that do not know about source switching: the CLI needs v1.189.1 or later for `qovery service switch-source`, and the Console needs v1.394.0 or later for Settings > Source on applications and jobs. Ask the user to update them before editing the service there.
- **The cluster's engine**: a container that builds from Git needs engine v1.417.0 or later, and an application that runs an image needs v1.425.0 or later. The API saves the switch on an older engine, but the deployment fails (see [errors.md](errors.md)).

Move on to Phase 2 (to Git) or Phase 5 (back to an image).
