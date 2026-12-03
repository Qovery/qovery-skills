#!/usr/bin/env bash
# Tests for qovery-switch-source/scripts/check-kept-fields.sh on GET responses of each service kind.
# Run from the repo root: bash scripts/test-check-kept-fields.sh
# shellcheck disable=SC2016  # the $names in single quotes are jq variables
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$REPO_ROOT/qovery-switch-source/scripts/check-kept-fields.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

IMAGE='{"image": {"image_name": "acme/api", "tag": "1.4.2", "registry": {"id": "r1"}}}'
GIT='{"git_repository": {"url": "https://github.com/acme/api.git", "branch": "main", "root_path": "/",
      "dockerfile_path": "Dockerfile", "docker_target_build_stage": "runtime"}}'
JOB_GIT='{"docker": {"git_repository": {"url": "https://github.com/acme/jobs.git", "branch": "main"},
          "dockerfile_path": "Dockerfile", "docker_target_build_stage": null}}'

# fixture NAME BASE_JSON JQ_EDIT: writes $WORK/NAME.json
fixture() { jq -n --argjson image "$IMAGE" --argjson git "$GIT" --argjson job_git "$JOB_GIT" "$2 | $3" >"$WORK/$1.json"; }

LONG_RUNNING='{id: "s1", name: "api", environment: {id: "e1"}, cpu: 500, memory: 512, gpu: 0, icon_uri: "app://qovery-console/container",
  min_running_instances: 1, max_running_instances: 2, healthchecks: {}, auto_preview: false, auto_deploy: true,
  ports: [{id: "p1", internal_port: 8080, publicly_accessible: true, public_path: "/api"}],
  storage: [{id: "v1", type: "FAST_SSD", size: 10, mount_point: "/data"}], labels_groups: [{id: "l1", name: "team"}]}'
JOB='{id: "j1", name: "nightly", environment: {id: "e1"}, service_type: "JOB", cpu: 500, memory: 512, gpu: 0, icon_uri: "app://qovery-console/cron-job",
  max_nb_restart: 1, max_duration_seconds: 300, port: null, healthchecks: {}, auto_preview: true, auto_deploy: false}'
CRON="$JOB + {job_type: \"CRON\", schedule: {cronjob: {scheduled_at: \"0 3 * * *\", timezone: \"Europe/Paris\", arguments: [\"run\"]}}}"
LIFECYCLE="$JOB + {job_type: \"LIFECYCLE\", schedule: {on_start: {arguments: [\"migrate\"]}}}"

fixture container-image "$LONG_RUNNING" '. + {service_type: "CONTAINER", source: $image}'
fixture container-git "$LONG_RUNNING" '. + {service_type: "CONTAINER", source: $git, build_settings: {timeout_max_sec: 1800}}'
fixture container-git-off "$LONG_RUNNING" '. + {service_type: "CONTAINER", source: $git, auto_deploy: false}'
fixture container-git-no-port "$LONG_RUNNING" '. + {service_type: "CONTAINER", source: $git, ports: []}'
fixture container-git-no-stage "$LONG_RUNNING" '. + {service_type: "CONTAINER", source: $git, build_settings: {timeout_max_sec: 1800}} | del(.source.git_repository.docker_target_build_stage)'
fixture container-legacy-image "$LONG_RUNNING" '. + {source: $image}'
fixture container-legacy-git "$LONG_RUNNING" '. + {source: $git}'
fixture application-git "$LONG_RUNNING" '. + {service_type: "APPLICATION", source: $git, git_repository: $git.git_repository}'
fixture application-image "$LONG_RUNNING" '. + {service_type: "APPLICATION", source: $image, auto_deploy: false}'
fixture application-image-on "$LONG_RUNNING" '. + {service_type: "APPLICATION", source: $image}'
fixture cron-git "$CRON" '. + {source: $job_git}'
fixture cron-git-inline "$CRON" '. + {source: $job_git} | .source.docker.dockerfile_raw = "FROM alpine"'
fixture cron-image "$CRON" '. + {source: $image}'
fixture cron-image-utc "$CRON" '. + {source: $image} | .schedule.cronjob.timezone = "Etc/UTC"'
fixture lifecycle-image "$LIFECYCLE" '. + {source: $image}'
fixture lifecycle-git "$LIFECYCLE" '. + {source: $job_git}'
fixture lifecycle-git-no-preview "$LIFECYCLE" '. + {source: $job_git, auto_preview: false}'
fixture no-source "$LONG_RUNNING" '. + {service_type: "CONTAINER"}'
fixture helm '{id: "h1", name: "chart"}' '. + {service_type: "HELM", source: {git: {}}}'
fixture container-bad-ports "$LONG_RUNNING" '. + {service_type: "CONTAINER", source: $git, ports: "none"}'

fail=0
# check NAME EXPECTED_STATUS EXPECTED_OUTPUT BEFORE AFTER [ENV...]
check() {
  local name="$1" status="$2" expected="$3" before="$4" after="$5" out rc=0
  shift 5
  out="$(env "$@" bash "$SCRIPT" "$WORK/$before.json" "$WORK/$after.json" 2>&1)" || rc=$?
  if [ "$rc" != "$status" ] || ! grep -q -- "$expected" <<<"$out"; then
    echo "FAIL $name: status $rc, output: $out"; fail=1
  fi
}

check "container to Git, triggers chosen" 0 'kept: .*volumes, groups; auto' container-image container-git-off AUTO_DEPLOY=false AUTO_PREVIEW=false
check "container to Git, stored triggers kept without flags" 0 'kept:' container-image container-git
check "container trigger differs from the chosen one" 1 'auto_deploy' container-image container-git AUTO_DEPLOY=false
check "container loses a port" 1 'internal_port' container-image container-git-no-port
check "container Git to Git keeps build settings and stage" 0 'build settings, target build stage' container-git container-git
check "container Git to Git loses its target stage" 1 'docker_target_build_stage' container-git container-git-no-stage
check "container response without service_type" 0 'kept:' container-legacy-image container-legacy-git
check "application to image turns auto-deploy off" 0 'kept:' application-git application-image
check "application to image with auto-deploy still on" 1 'auto_deploy' application-git application-image-on
check "application back to Git, auto-deploy chosen" 0 'kept:' application-image application-git AUTO_DEPLOY=true AUTO_PREVIEW=false
check "cronjob to image keeps its schedule" 0 'kept: .*schedule' cron-git cron-image
check "cronjob loses its timezone" 1 'timezone' cron-git cron-image-utc
check "cronjob Git to Git loses its inline Dockerfile" 1 'dockerfile_raw' cron-git-inline cron-git
check "lifecycle job to Git" 0 'kept:' lifecycle-image lifecycle-git
check "lifecycle job preview reset" 1 'auto_preview' lifecycle-image lifecycle-git-no-preview
check "response without source" 2 'holds no `source`' no-source container-git
check "two kinds of service" 2 'not the same kind' container-image application-image
check "kind without a switchable source" 2 'HELM service has no source to switch' helm helm
check "settings that cannot be read" 2 'cannot read the kept settings' container-image container-bad-ports
check "invalid trigger value" 2 'AUTO_DEPLOY must be true or false' container-image container-git AUTO_DEPLOY=yes

if [ "$fail" != 0 ]; then
  echo "check-kept-fields tests failed."
  exit 1
fi
echo "All check-kept-fields tests passed."
