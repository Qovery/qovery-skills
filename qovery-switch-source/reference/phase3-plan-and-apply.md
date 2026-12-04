# Phase 3 — Plan and apply

Goal: the user approves an exact plan, the switch is applied, and nothing else changed.

`<path>` is `container/<containerId>`, `application/<applicationId>` or `job/<jobId>`.

## 1. Plan summary (confirmation gate)

Show this, filled from `before.json` and `body.json`, and wait for an explicit yes:

```
Switch source — <service name> (<container | application | cron job | lifecycle job>, <environment name>)

From:  <image: registry / image:tag>   or   <Git: repository @ branch, root path, Dockerfile>
To:    <Git: repository @ branch, root path, Dockerfile, token name>   or   <image: registry / image:tag>

Kept:  service id, name, volumes (<n>: id, size, mount path), ports (<list>), resources,
       instances, health checks, autoscaling: compared after the switch. Volume data is not
       compared: the volumes are kept, and the user checks the data after the deploy.
       For a job, instead of volumes, ports and instances: schedule (<cron expression and
       timezone | lifecycle events>), restart and duration limits.
       Variables and secrets, custom domains, deployment stage: not in the request, not compared.
       An application's startup timeout: not returned by the GET, so not compared; state the
       value sent (STARTUP_TIMEOUT) or that none was.
Auto:  auto-deploy <on|off> -> <on|off>, previews <on|off> -> <on|off>. On Git, auto-deploy
       deploys every push to <branch>; on an image, it deploys a new tag of the image
       (an application on an image never auto-deploys).
Not deployed: the switch only saves the new source. The service keeps running its current
       image until the next deployment<, or until the next push to <branch> when auto-deploy is
       on: that push deploys without another confirmation>. A cron job keeps running its
       current image on schedule until then.

Next:  if Git: deploy a commit (Phase 4), then <check the auto-deploy webhook | set up the CI job that
       deploys the commit | deploy each new commit by hand (no CI)>.
       if image: deploy the image (Phase 5: a container with {}, an application or a job with
       image_tag), then restore the CI that builds and pushes the image, if any.
```

## 2. Apply

### With the API

```bash
qovery api <path> --method PUT --input - < body.json > put-response.json \
  && qovery api <path> > after.json
```

If the PUT fails, `qovery api` exits non-zero and `put-response.json` holds the API error: nothing was saved, find the message in [errors.md](errors.md). On success, `after.json` is a fresh GET, the same shape as `before.json`.

With `curl`, send the body from the file (`-d @body.json`): pasting a long JSON body into a terminal can wrap it with line breaks, which the API rejects as invalid JSON.

### With the CLI

Use it only when the CLI conditions in SKILL.md hold, and show the command in the plan so the user approves it. Git flags left out fall back to `--git-root-path /` and `--dockerfile-path Dockerfile`: pass both when the service uses other values.

```bash
qovery service switch-source --<application|container|cronjob|lifecycle> <name> <source flags> \
  && qovery api <path> > after.json
```

The CLI sends the stored `auto_deploy` and `auto_preview` back after the switch, so run the check below with `AUTO_DEPLOY` and `AUTO_PREVIEW` set to the values in `before.json` (`false` for `auto_deploy` on an application that now runs an image).

## 3. Check the result

1. The `source` in `after.json` matches the plan (`git_repository` or `image`; on a job `docker` or `image`).
2. `auto_deploy` and `auto_preview` match the plan. On a Git source, `build_settings` is present.
3. Run the kept-fields check:

```bash
AUTO_DEPLOY=<true|false> AUTO_PREVIEW=<true|false> \
  bash '__QOVERY_SKILL_DIR__/scripts/check-kept-fields.sh' before.json after.json
```

Pass the same `AUTO_DEPLOY` and `AUTO_PREVIEW` as the body (leave them unset if the body did). It must print `kept: …`. If it prints changed fields, stop, show them to the user, and do not deploy. Don't retry from a fresh GET: it already reflects the change. A field that changed can be set back from `before.json` with a new plan and a yes; a removed port comes back as a new port without its old id, and a removed volume cannot be restored with its data.

**Only a flag the user turned on came back false**: on a switch the API can take a flag sent equal to its stored value as left out, so a flag the user chose that was already on before the switch is reset. Rebuild the body from `after.json` with the same `AUTO_DEPLOY`, `AUTO_PREVIEW` and `source.json`, show the user a flag-only plan (the flag, its stored value, the value to send), and send the body once more only after an explicit yes: the stored value now differs, so it applies. Do this only for that case, and only when the first plan already showed the flag on.

On an API error, nothing was saved: find the message in [errors.md](errors.md), fix the input, rebuild the body, and show the plan again if it changed.

Move on to Phase 4.
