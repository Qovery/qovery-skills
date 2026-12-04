# Errors during a switch or deploy

Every check runs before anything is saved: an error means the service is unchanged. Fix the input, rebuild the body from a fresh GET, and try again.

## On `PUT /container/{containerId}`

| Message (or status) | Cause | Fix |
|---|---|---|
| `send \`source\` or \`registry_id\`, \`image_name\` and \`tag\`, not both` | `source` and the flat image fields both ask for a change and do not name the same image. A side that repeats what the container already has is ignored, so a body copied from the GET is accepted | Rebuild with `build-switch-body.sh`, which sends only `source` |
| `send all of \`registry_id\`, \`image_name\` and \`tag\`, or none of them to keep the image` | Only some flat image fields were sent on an image container, often a GET copy with only `tag` changed (GET returns `registry.id`, not `registry_id`) | Rebuild with `build-switch-body.sh`, or send all three flat fields |
| `send \`source.image.registry_id\`` | A switch from Git back to an image without the registry: the API never guesses it from the cluster's own build registry | Add `registry_id` to `source.image` (Phase 5); list registries with `organization/{organizationId}/containerRegistry` |
| `this container builds from git: send \`source.image\` to switch back to an image` | Flat image fields different from the running image were sent to a Git container, often by an older Console, CLI or Terraform provider | Switch back with `source.image` (Phase 5), or update the client that sent the edit |

## On `PUT /application/{applicationId}`

| Message (or status) | Cause | Fix |
|---|---|---|
| 400 naming `source`, with `git_repository`, `dockerfile_path`, `docker_target_build_stage` or `build_settings` | The flat Git fields were sent with an image source, often a GET copy of a Git application | Rebuild with `build-switch-body.sh`, which sends only `source` |
| 400 on `source` and the flat Git fields | Both ask for a change on a Git application and do not name the same repository and Dockerfile | Rebuild with `build-switch-body.sh`; to change the repository or branch, put it in `source.git_repository` |
| 400 naming `auto_deploy` | `auto_deploy: true` with an image source: the API refuses the request, because an application does not auto-deploy on a new tag | Send `auto_deploy` false or leave it out (the body builder does), and deploy by `image_tag` |
| 400 on `source`: both or neither of `image` and `git_repository` | The source file holds both keys, or none | One key per source file (Phase 2, Phase 5) |
| `send \`source.image.registry_id\`` | A switch from Git back to an image without the registry | Add `registry_id` to `source.image` (Phase 5) |
| 404 on the registry | `registry_id` names a registry of another organization; the response does not name it | List the organization's registries with `organization/{organizationId}/containerRegistry` |

## On `PUT /job/{jobId}`

| Message (or status) | Cause | Fix |
|---|---|---|
| 400 on `source` | Both `image` and `docker` were sent | One key per source file; the body builder sends only the new one |
| 400 on the image | `image_name` with `tag` is not in the registry | Check the image name and the exact tag in the registry |
| 404 on the registry | `registry_id` names a registry of another organization; the response does not name it | List the organization's registries with `organization/{organizationId}/containerRegistry` |

## On the PUT of any kind

| Message (or status) | Cause | Fix |
|---|---|---|
| `JSON parse error … CTRL-CHAR` | The terminal wrapped a pasted JSON body | Send the body from a file: `--input - < body.json` or `curl -d @body.json` |
| Error on the Git token or the repository | The token is not in the organization, cannot read the repository, or the branch is missing | Pick another token from `organization/{organizationId}/gitToken`, check the branch name and the repository URL |
| Error on the Dockerfile | No Dockerfile at `root_path` + `dockerfile_path` on that branch | `root_path` is relative to the repository root and `dockerfile_path` is relative to `root_path`: with the Dockerfile at `services/api/Dockerfile`, send `root_path: /services/api` and `dockerfile_path: Dockerfile` |
| Error on build settings | Builder CPU, memory or timeout above the cluster's limits | Lower the values, or leave build settings out to use the defaults |
| Not found on the registry, on a switch to an image | The registry id is not one of the organization's registries | List them with `organization/{organizationId}/containerRegistry` |
| Error on the image, on a switch to an image | The tag does not exist in that registry | Check the image name and tag in the registry |
| 403 | The user cannot edit this service | Editing a service needs the admin permission on it; use a token or an account that has it |

## On `POST /<path>/deploy`

`<path>` is `container/{containerId}`, `application/{applicationId}` or `job/{jobId}`.

| Message (or status) | Cause | Fix |
|---|---|---|
| Error on `image_tag` | A tag was sent to a Git service, usually by an old CI step | Send `git_commit_id` instead, and update the CI step (Phase 4) |
| Error on `git_commit_id` | A commit was sent to a service that runs an image | Send `image_tag` (a container takes `{}`), or switch the service to Git first |
| Build failed | The Dockerfile does not build on the cluster's builder | Read the build logs; check build arguments the CI used to pass, the target stage, and the builder's memory |
| Deployment failed on an older engine | A container that builds from Git needs engine v1.417.0 or later, and an application that runs an image needs v1.425.0 or later. The API saves the switch on any engine. On an older engine the application does not change in the cluster, and other services in the same deployment may not be deployed | Upgrade the cluster's engine, or switch back to the previous source (Phase 5, or Phase 2) |
| Deployment failed after the build | The new image does not start (port, health check, missing variable) | Use `qovery-troubleshoot`; the switch itself is not the cause. To go back, switch to the previous image (Phase 5), then deploy it: the switch alone changes only the configuration |

## On `POST /service/{serviceId}/gitWebhook/sync`

| Status | Cause | Fix |
|---|---|---|
| 424 | The Git account or token the service uses can't manage webhooks on the repository | Give it admin rights on the repository; a Git token also needs the webhooks permission. Or let a repository admin add the webhook, then check `gitWebhookStatus` again |
| 429 | The Git provider's rate limit | Wait, then check `gitWebhookStatus` again |
