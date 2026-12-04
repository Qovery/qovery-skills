#!/usr/bin/env bash
# A service update replaces the whole service: a port or volume left out of the body is removed.
# Start from the current GET response so the only change in the body is the new source.
# Handles containers, applications and jobs (cron and lifecycle).
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
usage: [KIND=application|container|job] [AUTO_DEPLOY=true|false] [AUTO_PREVIEW=true|false]
       [STARTUP_TIMEOUT=seconds] build-switch-body.sh SERVICE_JSON SOURCE_JSON [BUILD_SETTINGS_JSON]
  SERVICE_JSON         file holding the GET response of the service: /container/{id}, /application/{id} or /job/{id}
  SOURCE_JSON          file holding {"git_repository": {...}} or {"image": {...}}; for a job also
                       {"docker": {...}}. A job's {"git_repository": {...}} is wrapped into "docker"
  BUILD_SETTINGS_JSON  optional file holding build settings (Git source only);
                       without it, a Git service keeps its current build settings
  KIND                 only when the GET response has neither service_type nor job_type; a value that
                       disagrees with the response is refused
  AUTO_DEPLOY, AUTO_PREVIEW  the flags the user chose; when unset, a switch between Git and an
                       image sends false and an update that keeps the source kind keeps the
                       current value. An application with an image source always sends auto_deploy false
  STARTUP_TIMEOUT      application only: its GET response does not return this value, and an update
                       without it can reset it to 30; pass the one the user wants
Prints the PUT request body on stdout.
EOF
  exit 2
}

[ "$#" -ge 2 ] && [ "$#" -le 3 ] || usage
command -v jq >/dev/null || { echo "jq is required" >&2; exit 2; }

service="$1"
source_file="$2"
build_settings='null'
[ -n "${3:-}" ] && build_settings="$(cat "$3")"

flag_json() {
  case "${1:-}" in
    '') echo null ;;
    true|false) echo "$1" ;;
    *) echo "$2 must be true or false" >&2; exit 2 ;;
  esac
}
auto_deploy="$(flag_json "${AUTO_DEPLOY:-}" AUTO_DEPLOY)"
auto_preview="$(flag_json "${AUTO_PREVIEW:-}" AUTO_PREVIEW)"

case "${STARTUP_TIMEOUT:-}" in
  '') startup_timeout=null ;;
  *[!0-9]*) echo "STARTUP_TIMEOUT must be a number of seconds" >&2; exit 2 ;;
  *) startup_timeout="$STARTUP_TIMEOUT" ;;
esac

actual_kind="$(jq -r 'if .service_type then (.service_type | ascii_downcase) elif .job_type then "job" else "" end' "$service")"
if [ -n "${KIND:-}" ] && [ -n "$actual_kind" ] && [ "$KIND" != "$actual_kind" ]; then
  echo "KIND=$KIND does not match the GET response, which is a $actual_kind: leave KIND unset" >&2
  exit 2
fi
kind="${actual_kind:-${KIND:-}}"
case "$kind" in
  application|container|job) ;;
  '') echo "cannot tell the kind of service from the GET response: set KIND=application, container or job" >&2; exit 2 ;;
  *) echo "a $kind service has no source to switch: only containers, applications and jobs do" >&2; exit 2 ;;
esac

if [ "$kind" = application ] && [ -z "${STARTUP_TIMEOUT:-}" ] \
   && [ "$(jq -r 'has("startup_timeout")' "$service")" = false ]; then
  echo "warning: an application's startup_timeout is not in the GET response; without STARTUP_TIMEOUT the update can reset it to 30 seconds" >&2
fi

jq --slurpfile src "$source_file" --argjson bs "$build_settings" --arg kind "$kind" \
   --argjson deploy "$auto_deploy" --argjson preview "$auto_preview" --argjson startup "$startup_timeout" '
  def present: with_entries(select(.value != null));
  def prune: walk(if type == "object" then present else . end);
  def is_git: has("git_repository") or has("docker");
  def group_ids: [(. // [])[] | {id}];
  def port_bodies: [(.ports // [])[] | {id, name, internal_port, external_port, publicly_accessible,
                                        is_default, protocol, public_path, public_path_rewrite} | present];
  def volume_bodies: [(.storage // [])[] | {id, type, size, mount_point}];
  def job_schedule:
    if .job_type == "KEDA" or (.schedule // {} | has("keda"))
    then error("this job runs on KEDA: its scalers cannot be rebuilt from the GET response, so the switch is not built here; use Settings > Source in the Console")
    elif (.schedule // {} | has("cronjob"))
    then {cronjob: (.schedule.cronjob | {arguments, entrypoint, timezone, scheduled_at} | prune)}
    else (.schedule // {} | {on_start, on_stop, on_delete, lifecycle_type} | prune)
    end;

  ($src[0]) as $raw
  | if (.source // null) == null
    then error("the GET response has no source: the API predates source switching") else . end
  | if ($raw | type) != "object" then error("SOURCE_JSON must be a JSON object") else . end
  | if ([$raw | keys[] | select(. == "git_repository" or . == "docker" or . == "image")] | length) != 1
    then error("SOURCE_JSON must hold exactly one of git_repository, docker or image") else . end
  | if ([$raw | keys[] | select(. != "git_repository" and . != "docker" and . != "image")] | length) != 0
    then error("SOURCE_JSON holds a key other than git_repository, docker or image") else . end
  | (if $kind == "job" and ($raw | has("git_repository"))
     then {docker: ({git_repository: ($raw.git_repository | {url, provider, branch, root_path, git_token_id} | present),
                     dockerfile_path: $raw.git_repository.dockerfile_path,
                     docker_target_build_stage: $raw.git_repository.docker_target_build_stage} | present)}
     else $raw end) as $source
  | ($source | is_git) as $to_git
  | (.source | is_git) as $was_git
  | ($was_git != $to_git) as $switches_kind
  | if $kind != "job" and ($source | has("docker"))
    then error("docker is the source key of a job: use git_repository or image") else . end
  | if ($to_git | not) and ($source.image.registry_id // "") == ""
    then error("SOURCE_JSON image must hold registry_id: pick one from organization/{organizationId}/containerRegistry") else . end
  | if $kind == "job" and $to_git and (($source.docker.dockerfile_path // "") == "") and (($source.docker.dockerfile_raw // "") == "")
    then error("a job source built from Git needs dockerfile_path (or dockerfile_raw)") else . end
  | if $kind == "application" and ($to_git | not) and $deploy == true
    then error("AUTO_DEPLOY=true: the API refuses auto_deploy on an application with an image source; leave it unset or false") else . end
  | (if $deploy == null
     then (if $switches_kind then false else (.auto_deploy // false) end)
     else $deploy end) as $deploy_flag
  | (if $preview == null
     then (if $switches_kind then false else (.auto_preview // false) end)
     else $preview end) as $preview_flag
  | (if $kind == "application" and ($to_git | not) then false else $deploy_flag end) as $deploy_sent
  | (if $to_git then ($bs // .build_settings) else null end) as $build_settings_sent
  | (if $kind == "job" then
      ({
        name, description, cpu, memory, gpu, ephemeral_storage_in_gib, max_nb_restart, max_duration_seconds,
        port, cpu_architecture, icon_uri,
        annotations_groups: (.annotations_groups | group_ids),
        labels_groups: (.labels_groups | group_ids),
        schedule: job_schedule,
        auto_deploy: $deploy_sent,
        auto_preview: $preview_flag,
        build_settings: $build_settings_sent,
        source: $source
      } | present)
    else
      ({
        name, description, arguments, entrypoint, cpu, memory, gpu,
        min_running_instances, max_running_instances, ephemeral_storage_in_gib,
        cpu_architecture, icon_uri, autoscaling,
        ports: port_bodies,
        storage: volume_bodies,
        annotations_groups: (.annotations_groups | group_ids),
        labels_groups: (.labels_groups | group_ids),
        auto_deploy: $deploy_sent,
        auto_preview: $preview_flag,
        startup_timeout: (if $kind == "application" then ($startup // .startup_timeout) else null end),
        build_settings: $build_settings_sent,
        source: $source
      } | present)
    end)
  + {healthchecks: (.healthchecks // {})}
' "$service"
