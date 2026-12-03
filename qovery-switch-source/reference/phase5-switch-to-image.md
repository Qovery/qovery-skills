# Phase 5 — Switch to a registry image

Goal: the service pulls an image from a registry, with the same service, volumes and variables. This is the way back for a service this skill switched to Git, and the way in for an application or a job whose image a CI now builds.

## 1. Pick the image

- **Registry**: list the organization's registries and let the user pick one. The registry must belong to the same organization as the service. When this journey started from an image (Phase 1 `before.json`), offer that registry and image first: an organization often has several registries of the same kind.

```bash
qovery api organization/<organizationId>/containerRegistry
```

- **Image and tag**: the API checks that the tag exists in that registry before saving, so ask for an exact tag (`1.4.2`, a commit sha), not a moving one, when the image is built by CI.
- A service on Git runs the last Qovery build, stored in the cluster's own registry, which Qovery manages. Prefer an image from the user's own registry.

Give the registry to `--image-registry` by its name or its id from the list above, not the `registry.id` of a Git container's GET response, which is the cluster's build registry.

## 2. Triggers, command, confirm, apply, check

Keep Phase 1's `before.json`. When the service was switched to Git earlier in this journey, save its Git state under another name:

```bash
qovery api <service path> > before-back.json    # application/<id>, container/<id> or job/<id>
```

Below, `before-back.json` is that file, or `before.json` when the journey starts here.

Ask about the two triggers, whose meaning changes with the source:

- **Container, cronjob, lifecycle job**: whether Qovery should deploy each new tag of the image (`--auto-deploy`) and run this service in preview environments (`--auto-preview`). When Phase 1's `before.json` comes from an image, offer its values first. With auto-deploy on, a new tag pushed after the switch deploys without another confirmation: say so in the plan.
- **Application**: an application on an image cannot have auto-deploy on. The command refuses `--auto-deploy` before any API call: give `--auto-deploy=false`, and tell the user that each new tag is deployed from CI (step 3). Ask about previews only.

Give both in the command, on or off, with `=`; with no answer from the user, give `=false`.

```bash
qovery service switch-source --organization '<organization>' --project '<project>' --environment '<environment>' \
  --application '<name>' \
  --image-registry '<registry name or id>' --image-name 'acme/api' --image-tag '1.4.2' \
  --auto-deploy=false --auto-preview=<true|false>
```

Use the kind's flag (`--application`, `--container`, `--cronjob` or `--lifecycle`) and leave out `--deploy` and `--watch`. Show the Phase 3 plan summary with this command; its last line reads: deploy the image (step 3), and the auto-deploy state. Wait for a yes. Then:

```bash
<the command of the plan> \
  && qovery api <service path> > after.json \
  && AUTO_DEPLOY=<true|false> AUTO_PREVIEW=<true|false> \
     bash '__QOVERY_SKILL_DIR__/scripts/check-kept-fields.sh' before-back.json after.json
```

After the switch, `source.image` holds the chosen image, `build_settings` is gone, and the Git link is removed. A container's flat `registry`, `image_name` and `tag` show the new image at once, while the cluster keeps running the last build until the next deployment.

## 3. Deploy (confirm first)

```bash
echo '{}' | qovery api <service path>/deploy --method POST --input -
```

A job runs its command with the new image: a lifecycle job during this deployment when it listens to the start event, a cronjob at its next schedule. Say so before the yes.

Follow the deployment with `qovery api <service path>/status` until `state` is `DEPLOYED` with a `last_deployment_date` after the switch: a container's flat image fields already showed the new image before the deploy, so they prove nothing. Then save a fresh GET as `deployed.json` and run `check-kept-fields.sh before-back.json deployed.json` with the same flags, and suggest the user check the data on the volumes.

Then set up how new tags get deployed:

- **A CI builds and pushes the image**: its last step deploys the tag it pushed, with `{"image_tag": "<tag>"}` on the same deploy endpoint, or with the CLI: `qovery application deploy --application '<name>' --tag '<tag>'` (`qovery container deploy --container`, `qovery cronjob deploy --cronjob`, `qovery lifecycle deploy --lifecycle`). When that CI was changed in Phase 4 to deploy a commit, remind the user to turn it back to building and pushing the image, then deploying it by tag.
- **A CI step deploys a commit** (`git_commit_id`) on this service: it is refused now. Replace it with the deploy by tag.
