# Errors during a switch or deploy

The command and the API check a request before saving anything, so an error normally means the service is unchanged. One case differs: the command can send the edit twice, and an error on the second call leaves the new source saved. Always read the service again before running the command a second time (Phase 3), then fix the input and show the plan again when the command changed.

## From `qovery service switch-source`, before any API write

| Message | Cause | Fix |
|---|---|---|
| `unknown command "switch-source"`, or `unknown flag: --auto-deploy` | The installed CLI predates the command or its trigger flags | Ask the user to update the CLI (`qovery upgrade`) and stop before any write (Phase 1) |
| `name the service to switch with one of …`, `use only one of …`, `give the new source: …`, `use either the image flags … or the Git flags …, not both`, `… are all required to switch to an image`, `--git-repository is required to switch to Git`, `--git-provider must be GITHUB, GITLAB or BITBUCKET` | A flag of the command is missing, doubled or misspelled | Write the command again from Phase 2 (Git) or Phase 5 (image): one kind flag, one source |
| `unexpected argument false: give a trigger its value with =` | A trigger was written `--auto-deploy false` | Write `--auto-deploy=false`, `--auto-preview=false` |
| `an application running a registry image cannot have auto-deploy on` | `--auto-deploy` on an application switched to an image | Give `--auto-deploy=false`; CI deploys each new tag (Phase 5) |
| `cannot tell the Git provider of <url>` | The repository is not on `github.com`, `gitlab.com` or `bitbucket.org` | Add `--git-provider GITHUB`, `GITLAB` or `BITBUCKET` |
| `organization … not found`, `project … not found`, `environment … not found`, `<kind> … not found` | A name is wrong, or the kind flag does not match the service | Read the names and the kind again (Phase 1) |
| `container registry … not found` | `--image-registry` is not the name or id of one of the organization's registries | List them with `organization/{organizationId}/containerRegistry` |
| `--watch only applies with --deploy` | `--watch` without `--deploy` | Leave both out: the deployment is its own step |

## From the API, through the command

| Message (or status) | Cause | Fix |
|---|---|---|
| Error on the Git token or the repository | The token is not in the organization, cannot read the repository, or the branch is missing | Pick another token from `organization/{organizationId}/gitToken`, check the branch name and the repository URL |
| Error on the Dockerfile | No Dockerfile at the root path + Dockerfile path on that branch | The root path is relative to the repository root and the Dockerfile path is relative to the root path: with the Dockerfile at `services/api/Dockerfile`, give `--git-root-path /services/api` and `--dockerfile-path Dockerfile` |
| Error on the image, on a switch to an image | The tag does not exist in that registry | Check the image name and tag in the registry |
| `this container builds from git: send \`source.image\` to switch back to an image` | Not from this command: an older Console, CLI or Terraform provider edited a Git container with image fields | Update that client; to go back to an image, run Phase 5 |
| 403 | The user cannot edit this service | Editing a service needs the admin permission on it; use a token or an account that has it |

## On `POST /<service path>/deploy`

| Message (or status) | Cause | Fix |
|---|---|---|
| Error on `image_tag` | A tag was sent to a Git service, usually by an old CI step | Send `git_commit_id` instead, and update the CI step (Phase 4) |
| Error on `git_commit_id` | A commit was sent to a service on an image | Send `image_tag`, or switch the service to Git first |
| Build failed | The Dockerfile does not build on the cluster's builder | Read the build logs; check build arguments the CI used to pass, the target stage (Phase 2.3), and the builder's memory |
| Deployment failed after the build | The new image does not start (port, health check, missing variable) | Use `qovery-troubleshoot`; the switch itself is not the cause. To go back, switch to the previous image (Phase 5), then deploy it: the switch alone changes only the configuration |

## On `POST /service/{serviceId}/gitWebhook/sync`

| Status | Cause | Fix |
|---|---|---|
| 424 | The Git account or token the service uses can't manage webhooks on the repository | Give it admin rights on the repository; a Git token also needs the webhooks permission. Or let a repository admin add the webhook, then check `gitWebhookStatus` again |
| 429 | The Git provider's rate limit | Wait, then check `gitWebhookStatus` again |
