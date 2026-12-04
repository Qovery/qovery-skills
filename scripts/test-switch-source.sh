#!/usr/bin/env bash
# Tests for qovery-switch-source/scripts/build-switch-body.sh and check-kept-fields.sh
# against fixture GET responses of a container, an application and cron and lifecycle jobs.
# Run from the repo root: bash scripts/test-switch-source.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$REPO_ROOT/qovery-switch-source/scripts/build-switch-body.sh"
CHECK="$REPO_ROOT/qovery-switch-source/scripts/check-kept-fields.sh"
FX="$REPO_ROOT/scripts/fixtures/switch-source"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

command -v jq >/dev/null || { echo "jq is required" >&2; exit 2; }

fail=0

# body NAME ASSERTION FIXTURE SOURCE [ENV=VALUE...]: builds the body, then asserts a jq expression is true on it.
body() {
  local name="$1" assertion="$2" fixture="$3" source="$4"; shift 4
  local out
  if ! out="$(env "$@" bash "$BUILD" "$FX/$fixture.json" "$FX/$source.json" 2>"$WORK/err")"; then
    echo "FAIL $name: builder failed: $(cat "$WORK/err")"; fail=1; return
  fi
  if jq -e "$assertion" >/dev/null <<<"$out"; then
    echo "ok   $name"
  else
    echo "FAIL $name: '$assertion' is false on: $(jq -c . <<<"$out")"; fail=1
  fi
}

# refused_files NAME EXPECTED_MESSAGE SERVICE_FILE SOURCE_FILE [ENV=VALUE...]: the builder must exit non-zero
# and print the message on stderr.
refused_files() {
  local name="$1" expected="$2" service="$3" source="$4"; shift 4
  local status=0
  env "$@" bash "$BUILD" "$service" "$source" >"$WORK/out" 2>"$WORK/err" || status=$?
  if [ "$status" -eq 0 ]; then
    echo "FAIL $name: builder exited 0 and accepted the input"; fail=1; return
  fi
  if grep -qF -- "$expected" "$WORK/err"; then
    echo "ok   $name"
  else
    echo "FAIL $name: error '$(cat "$WORK/err")' does not mention '$expected'"; fail=1
  fi
}

# refused NAME EXPECTED_MESSAGE FIXTURE SOURCE [ENV=VALUE...]: same, with fixtures from $FX.
refused() {
  local name="$1" expected="$2" fixture="$3" source="$4"; shift 4
  refused_files "$name" "$expected" "$FX/$fixture.json" "$FX/$source.json" "$@"
}

# checked NAME EXPECTED_EXIT BEFORE_FILE AFTER_FILE EXPECTED_TEXT [ENV=VALUE...]
checked() {
  local name="$1" expected_exit="$2" before="$3" after="$4" expected_text="$5"; shift 5
  local status=0
  env "$@" bash "$CHECK" "$before" "$after" >"$WORK/out" 2>&1 || status=$?
  if [ "$status" != "$expected_exit" ]; then
    echo "FAIL $name: exit $status, expected $expected_exit: $(cat "$WORK/out")"; fail=1; return
  fi
  if grep -qF -- "$expected_text" "$WORK/out"; then
    echo "ok   $name"
  else
    echo "FAIL $name: output '$(cat "$WORK/out")' does not contain '$expected_text'"; fail=1
  fi
}

echo "-- container"
body "container to Git keeps ports, volumes and groups, drops the flat image fields" '
  (.ports | map(.id) == ["p0000000-0000-4000-8000-000000000001", "p0000000-0000-4000-8000-000000000002"])
  and .ports[0].public_path == "/api"
  and (.storage | map(.id) == ["s0000000-0000-4000-8000-000000000001"])
  and .annotations_groups == [{id: "a0000000-0000-4000-8000-000000000001"}]
  and (has("registry_id") or has("image_name") or has("tag") or has("registry") | not)
  and (.source | keys == ["git_repository"])
  and .cpu_architecture == "ARM64" and .ephemeral_storage_in_gib == 4' container-image source-git
body "container to Git sends both flags false unless chosen" '.auto_deploy == false and .auto_preview == false' container-image source-git
body "container to Git sends the flags the user chose" '.auto_deploy == true and .auto_preview == false' container-image source-git AUTO_DEPLOY=true
body "container to an image keeps auto_deploy when chosen" '.auto_deploy == true and (.source | keys == ["image"]) and (has("build_settings") | not)' container-image source-image AUTO_DEPLOY=true

echo "-- application"
body "application to Git keeps ports, volumes, autoscaling and groups" '
  (.ports | map(.id) == ["p0000000-0000-4000-8000-000000000011"])
  and (.storage | map(.id) == ["s0000000-0000-4000-8000-000000000011"])
  and .labels_groups == [{id: "b0000000-0000-4000-8000-000000000011"}]
  and .autoscaling == {mode: "NONE"}
  and .min_running_instances == 1 and .max_running_instances == 3 and .ephemeral_storage_in_gib == 2
  and (.source | keys == ["git_repository"])' application-image source-git
body "application to Git sends no flat Git fields" '
  has("git_repository") or has("dockerfile_path") or has("docker_target_build_stage") or has("build_mode") | not' application-image source-git
body "application to Git turns nothing on by itself" '.auto_deploy == false and .auto_preview == false' application-image source-git
body "application to Git sends the flags the user chose" '.auto_deploy == true and .auto_preview == true' application-image source-git AUTO_DEPLOY=true AUTO_PREVIEW=true
if bash "$BUILD" "$FX/application-image.json" "$FX/source-git.json" "$FX/build-settings.json" 2>/dev/null | jq -e '.build_settings == {timeout_max_sec: 3600, cpu_max_in_milli: 4000, ram_max_in_gib: 8}' >/dev/null; then
  echo "ok   application to Git sends the build settings file"
else
  echo "FAIL application to Git sends the build settings file"; fail=1
fi
body "application Git to Git keeps the stored build settings and flags" '
  .build_settings.timeout_max_sec == 3600 and .auto_deploy == true and .auto_preview == true' application-git source-git
body "application to an image sends source.image alone" '
  (.source | keys == ["image"]) and .source.image.registry_id == "r0000000-0000-4000-8000-0000000000bb"
  and (has("git_repository") or has("dockerfile_path") or has("docker_target_build_stage") or has("build_settings") or has("build_mode") | not)
  and .ports[0].id == "p0000000-0000-4000-8000-000000000021"' application-git source-image
body "application to an image always sends auto_deploy false" '.auto_deploy == false and .auto_preview == false' application-git source-image
body "application to an image still sends auto_preview when chosen" '.auto_deploy == false and .auto_preview == true' application-git source-image AUTO_PREVIEW=true
refused "application to an image refuses auto_deploy true" "AUTO_DEPLOY=true" application-git source-image AUTO_DEPLOY=true
body "application keeps startup_timeout out unless given" 'has("startup_timeout") | not' application-image source-git
body "application sends the startup_timeout given" '.startup_timeout == 45' application-image source-git STARTUP_TIMEOUT=45
refused "startup_timeout must be a number" "STARTUP_TIMEOUT" application-image source-git STARTUP_TIMEOUT=slow
if bash "$BUILD" "$FX/application-image.json" "$FX/source-git.json" 2>&1 >/dev/null | grep -q "startup_timeout"; then
  echo "ok   application without STARTUP_TIMEOUT warns on stderr"
else
  echo "FAIL application without STARTUP_TIMEOUT warns on stderr"; fail=1
fi
if STARTUP_TIMEOUT=45 bash "$BUILD" "$FX/application-image.json" "$FX/source-git.json" 2>&1 >/dev/null | grep -q "startup_timeout"; then
  echo "FAIL application with STARTUP_TIMEOUT still warns"; fail=1
else
  echo "ok   application with STARTUP_TIMEOUT does not warn"
fi
body "container never gets startup_timeout" 'has("startup_timeout") | not' container-image source-git STARTUP_TIMEOUT=45

echo "-- job"
body "cron job to Git wraps the repository in docker" '
  (.source | keys == ["docker"])
  and .source.docker.git_repository == {url: "https://github.com/acme/api.git", provider: "GITHUB", branch: "main", root_path: "/services/api", git_token_id: "t0000000-0000-4000-8000-000000000009"}
  and .source.docker.dockerfile_path == "Dockerfile"
  and .source.docker.docker_target_build_stage == "runtime"' job-cron-image source-git
body "cron job keeps schedule, timezone, limits and groups" '
  .schedule == {cronjob: {arguments: ["--full"], entrypoint: "/job", timezone: "Europe/Paris", scheduled_at: "0 3 * * *"}}
  and .max_nb_restart == 2 and .max_duration_seconds == 600 and .ephemeral_storage_in_gib == 1
  and .labels_groups == [{id: "b0000000-0000-4000-8000-000000000021"}]
  and .build_settings == {timeout_max_sec: 1800, cpu_max_in_milli: 4000, ram_max_in_gib: 8}
  and (has("ports") or has("storage") | not)' job-cron-image source-git
body "cron job to Git turns nothing on by itself" '.auto_deploy == false and .auto_preview == false' job-cron-image source-git
body "cron job to Git sends the flags the user chose" '.auto_deploy == true' job-cron-image source-git AUTO_DEPLOY=true
body "cron job to an image sends source.image alone, without build settings" '
  (.source | keys == ["image"]) and (has("build_settings") | not)
  and .schedule.cronjob.scheduled_at == "*/15 * * * *"' job-cron-docker source-image
if bash "$BUILD" "$FX/job-cron-docker.json" "$FX/source-image.json" "$FX/build-settings.json" 2>/dev/null | jq -e 'has("build_settings") | not' >/dev/null; then
  echo "ok   job to an image drops a build settings file"
else
  echo "FAIL job to an image drops a build settings file"; fail=1
fi
body "lifecycle job keeps its events and lifecycle type" '
  .schedule == {on_start: {arguments: ["migrate", "up"], entrypoint: "/bin/migrate"}, on_stop: {arguments: []}, on_delete: {arguments: ["cleanup"]}, lifecycle_type: "GENERIC"}
  and .port == 8081 and .annotations_groups == [{id: "a0000000-0000-4000-8000-000000000031"}]' job-lifecycle-image source-git
body "lifecycle job to an image" '(.source | keys == ["image"]) and .schedule.on_start.entrypoint == "/bin/migrate"' job-lifecycle-image source-image
refused "KEDA job is not built" "KEDA" job-keda source-git

echo "-- source file and service checks"
printf '%s\n' '{"image": {"image_name": "acme/api", "tag": "1.5.0"}}' >"$WORK/image-no-registry.json"
printf '%s\n' '{"git_repository": {"url": "https://github.com/acme/api.git", "provider": "GITHUB"}, "image": {"registry_id": "r", "image_name": "a", "tag": "1"}}' >"$WORK/both.json"
printf '%s\n' '{"git_repository": {"url": "https://github.com/acme/api.git", "provider": "GITHUB"}}' >"$WORK/job-git-no-dockerfile.json"
printf '%s\n' '{"docker": {"git_repository": {"url": "https://github.com/acme/api.git", "provider": "GITHUB"}, "dockerfile_path": "Dockerfile"}}' >"$WORK/docker-source.json"
for kind_fixture in container-image application-git job-cron-docker; do
  refused_files "image without registry_id on $kind_fixture" registry_id "$FX/$kind_fixture.json" "$WORK/image-no-registry.json"
done
printf '%s\n' '{"docker": {"git_repository": {"url": "https://github.com/acme/api.git", "provider": "GITHUB"}, "dockerfile_path": "Dockerfile"}, "image": {"registry_id": "r", "image_name": "a", "tag": "1"}}' >"$WORK/job-docker-and-image.json"
printf '%s\n' '{"image": {"registry_id": "r", "image_name": "a", "tag": "1"}, "tag": "1"}' >"$WORK/image-extra-key.json"
printf '%s\n' '[]' >"$WORK/source-array.json"
refused_files "source with a key other than the source keys" "other than" "$FX/container-image.json" "$WORK/image-extra-key.json"
refused_files "source that is not an object" "JSON object" "$FX/container-image.json" "$WORK/source-array.json"
refused_files "source with both git_repository and image" "exactly one" "$FX/container-image.json" "$WORK/both.json"
refused_files "job source with both git_repository and image" "exactly one" "$FX/job-cron-image.json" "$WORK/both.json"
refused_files "job source with both docker and image" "exactly one" "$FX/job-cron-image.json" "$WORK/job-docker-and-image.json"
refused_files "job source from Git without a Dockerfile" dockerfile_path "$FX/job-cron-image.json" "$WORK/job-git-no-dockerfile.json"
refused_files "docker source on an application" "source key of a job" "$FX/application-image.json" "$WORK/docker-source.json"
jq 'del(.source)' "$FX/container-image.json" >"$WORK/no-source.json"
refused_files "GET response without source" "predates source switching" "$WORK/no-source.json" "$FX/source-git.json"
jq '.service_type = "HELM"' "$FX/container-image.json" >"$WORK/unsupported-type.json"
refused_files "unsupported service type" "no source to switch" "$WORK/unsupported-type.json" "$FX/source-git.json"
jq 'del(.service_type)' "$FX/container-image.json" >"$WORK/no-type.json"
refused_files "GET response without service_type" "set KIND" "$WORK/no-type.json" "$FX/source-git.json"
refused "KIND=container cannot bypass the KEDA refusal" "does not match" job-keda source-git KIND=container
refused "KIND=job cannot turn a container into a job body" "does not match" container-image source-git KIND=job
if KIND=container bash "$BUILD" "$WORK/no-type.json" "$FX/source-git.json" 2>/dev/null | jq -e '.source.git_repository.provider == "GITHUB"' >/dev/null; then
  echo "ok   KIND names the service when the GET response does not"
else
  echo "FAIL KIND override"; fail=1
fi

echo "-- check-kept-fields"
jq 'del(.service_type, .job_type)' "$FX/job-cron-image.json" >"$WORK/untyped.json"
checked "a job without service_type is not compared as a container" 2 "$WORK/untyped.json" "$WORK/untyped.json" "set KIND"
checked "before and after of different kinds are refused" 2 "$FX/container-image.json" "$FX/job-cron-image.json" "same service"
checked "KIND cannot override the kind of the GET response" 2 "$FX/job-cron-image.json" "$FX/job-cron-image.json" "does not match" KIND=container
# after_of FIXTURE SOURCE_JQ [FLAGS_JQ]: a GET response after the switch, with the source replaced.
after_of() {
  jq "$2 | ${3:-.}" "$FX/$1.json" >"$WORK/after-$1.json"
  echo "$WORK/after-$1.json"
}
checked "container: untouched fields pass" 0 "$FX/container-image.json" \
  "$(after_of container-image '.source = {git_repository: {url: "u"}} | .auto_deploy = false | .auto_preview = false | del(.registry, .image_name, .tag)')" \
  "kept: id, name, environment, resources, instances"
checked "container: a removed volume is reported" 1 "$FX/container-image.json" \
  "$(after_of container-image '.source = {git_repository: {url: "u"}} | .auto_deploy = false | .auto_preview = false | .storage = []')" \
  "changed fields"
checked "container: flags chosen by the user pass" 0 "$FX/container-image.json" \
  "$(after_of container-image '.source = {git_repository: {url: "u"}} | .auto_deploy = true | .auto_preview = false')" \
  "kept:" AUTO_DEPLOY=true
checked "application: Git to image passes with auto_deploy false" 0 "$FX/application-git.json" \
  "$(after_of application-git '.source = {image: {image_name: "a", tag: "1"}} | .auto_deploy = false | .auto_preview = false | del(.git_repository, .build_settings, .dockerfile_path, .docker_target_build_stage, .build_mode)')" \
  "kept: id, name, environment, resources, instances"
checked "application: auto_deploy left on an image is reported" 1 "$FX/application-git.json" \
  "$(after_of application-git '.source = {image: {image_name: "a", tag: "1"}} | .auto_deploy = true | .auto_preview = false')" \
  "auto_deploy"
checked "application: a removed port is reported" 1 "$FX/application-image.json" \
  "$(after_of application-image '.source = {git_repository: {url: "u"}} | .auto_deploy = false | .auto_preview = false | .ports = []')" \
  "p0000000-0000-4000-8000-000000000011"
checked "application: a preview flag reset by the API is reported" 1 "$FX/application-git.json" \
  "$(after_of application-git '.source = {image: {image_name: "a", tag: "1"}} | .auto_deploy = false | .auto_preview = false')" \
  "auto_preview" AUTO_PREVIEW=true
checked "cron job: untouched fields pass" 0 "$FX/job-cron-image.json" \
  "$(after_of job-cron-image '.source = {docker: {dockerfile_path: "Dockerfile"}} | .auto_deploy = false | .auto_preview = false')" \
  "kept: id, name, environment, resources, restart and duration limits, health checks, schedule, groups"
checked "cron job: a changed schedule is reported" 1 "$FX/job-cron-image.json" \
  "$(after_of job-cron-image '.source = {docker: {dockerfile_path: "Dockerfile"}} | .auto_deploy = false | .auto_preview = false | .schedule.cronjob.scheduled_at = "* * * * *"')" \
  "scheduled_at"
checked "cron job: a changed timezone is reported" 1 "$FX/job-cron-image.json" \
  "$(after_of job-cron-image '.source = {docker: {dockerfile_path: "Dockerfile"}} | .auto_deploy = false | .auto_preview = false | .schedule.cronjob.timezone = "Etc/UTC"')" \
  "timezone"
checked "lifecycle job: a changed event is reported" 1 "$FX/job-lifecycle-image.json" \
  "$(after_of job-lifecycle-image '.source = {docker: {dockerfile_path: "Dockerfile"}} | .auto_deploy = false | .auto_preview = false | .schedule.on_start.entrypoint = "/bin/other"')" \
  "entrypoint"
checked "job: Git to Git compares the build settings" 1 "$FX/job-cron-docker.json" \
  "$(after_of job-cron-docker '.build_settings.timeout_max_sec = 1800')" \
  "timeout_max_sec"

if [ "$fail" -ne 0 ]; then
  echo "switch-source tests FAILED"
  exit 1
fi
echo "switch-source tests passed"
