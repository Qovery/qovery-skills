# Phase 3 — Plan and apply

Goal: the user approves an exact plan, the switch is applied, and nothing else changed.

## 1. Plan summary (confirmation gate)

Show this, filled from `before.json` and the command written in Phase 2 (Phase 5 for an image), and wait for an explicit yes:

```
Switch source — <application | container | cronjob | lifecycle job> <name> (<environment name>)

From:  <image: registry / image:tag>   or   <Git: repository @ branch, root path, Dockerfile>
To:    <Git: repository @ branch, root path, Dockerfile, token name>   or   <image: registry / image:tag>

Kept:  service id, name, resources, health checks, and for an application or a container volumes
       (<n>: id, size, mount path), ports (<list>), instances, autoscaling; for a job its schedule,
       restarts, duration and port: compared after the switch. Volume data is not compared: the
       volumes are kept, and the user checks the data after the deploy.
       Variables and secrets, custom domains, deployment stage: not in the request, not compared.
Auto:  auto-deploy <on|off> -> <on|off>, previews <on|off> -> <on|off>. On Git, auto-deploy
       deploys every push to <branch>; on an image, it deploys a new tag of the image
       <an application on an image: always off, new tags are deployed from CI>.
Not deployed: the switch only saves the new source. The service keeps running its current
       image until the next deployment<, or until the next push to <branch> when auto-deploy is
       on: that push deploys without another confirmation>.

Command:
       qovery service switch-source --organization '<organization>' --project '<project>' \
         --environment '<environment>' --<kind> '<name>' <source flags> \
         --auto-deploy=<true|false> --auto-preview=<true|false>

Next:  deploy a commit (Phase 4), then <check the auto-deploy webhook | set up the CI job that
       deploys the commit | deploy each new commit by hand (no CI)>.
```

Show the command in full, with every value: it is what runs after the yes, unchanged.

## 2. Apply

```bash
<the command of the plan> \
  && qovery api <service path> > after.json
```

The command prints `<Kind> <name> switched to …` and `Not deployed: the next deployment uses the new source`. If it fails, it exits non-zero and prints the error: find the message in [errors.md](errors.md). On success, `after.json` is a fresh GET, the same shape as `before.json`.

## 3. Check the result

1. The `source` in `after.json` matches the plan (the Git source, or `image`).
2. `auto_deploy` and `auto_preview` match the plan. On a Git source, `build_settings` is present.
3. Run the kept-fields check:

```bash
AUTO_DEPLOY=<true|false> AUTO_PREVIEW=<true|false> \
  bash '__QOVERY_SKILL_DIR__/scripts/check-kept-fields.sh' before.json after.json
```

Pass the same `AUTO_DEPLOY` and `AUTO_PREVIEW` as the command's `--auto-deploy` and `--auto-preview` (leave one unset only if its flag was left out). It must print `kept: …`. If it prints changed fields, stop, show them to the user, and do not deploy. Don't retry from a fresh GET: it already reflects the change. A field that changed can be set back by the user in the Console, from the value in `before.json`; a removed port comes back as a new port without its old id, and a removed volume cannot be restored with its data.

On an error, read the service again before anything else (`qovery api <service path>`) and compare its `source`, `auto_deploy` and `auto_preview` with `before.json` and with the plan. The API checks a request before saving anything, but the command can send the edit a second time, when the API answered other triggers than the ones given: an error on that second call leaves the new source saved, with triggers that are not the plan's. Never run the command again before this read. Then find the message in [errors.md](errors.md), fix the input, and show the plan again if the command changed.

Move on to Phase 4.
