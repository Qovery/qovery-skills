#!/usr/bin/env bash
# Prints every field that a source switch must keep but that differs between two GET responses.
# Handles containers, applications and jobs (cron and lifecycle).
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: [AUTO_DEPLOY=true|false] [AUTO_PREVIEW=true|false] check-kept-fields.sh BEFORE_JSON AFTER_JSON" >&2
  echo "  two GET responses of the same service (/container/{id}, /application/{id} or /job/{id}); pass the same AUTO_DEPLOY and AUTO_PREVIEW as build-switch-body.sh" >&2
  exit 2
fi
command -v jq >/dev/null || { echo "jq is required" >&2; exit 2; }

is_git='.source | has("git_repository") or has("docker")'
after_is_git="$(jq -r "$is_git" "$2")"
before_is_git="$(jq -r "$is_git" "$1")"
actual_kind="$(jq -r 'if .service_type then (.service_type | ascii_downcase) elif .job_type then "job" else "" end' "$2")"
if [ -n "${KIND:-}" ] && [ -n "$actual_kind" ] && [ "$KIND" != "$actual_kind" ]; then
  echo "KIND=$KIND does not match the GET response, which is a $actual_kind: leave KIND unset" >&2
  exit 2
fi
kind="${actual_kind:-${KIND:-}}"
before_kind="$(jq -r 'if .service_type then (.service_type | ascii_downcase) elif .job_type then "job" else "" end' "$1")"
if [ -n "$before_kind" ] && [ -n "$actual_kind" ] && [ "$before_kind" != "$actual_kind" ]; then
  echo "BEFORE_JSON is a $before_kind and AFTER_JSON is a $actual_kind: compare two GET responses of the same service" >&2
  exit 2
fi
case "$kind" in
  application|container|job) ;;
  '') echo "cannot tell the kind of service from the GET response: set KIND=application, container or job" >&2; exit 2 ;;
  *) echo "a $kind service has no source to switch: only containers, applications and jobs do" >&2; exit 2 ;;
esac

# Build settings exist only on a Git source. The auto-deploy and preview flags must match what the body sent:
# the value the user chose, else the stored one when the source kind stays, else false. An application with an
# image source always stores auto_deploy false.
flag_json() {
  case "${1:-}" in
    '') echo null ;;
    true|false) echo "$1" ;;
    *) echo "$2 must be true or false" >&2; exit 2 ;;
  esac
}
expected_flags="$(jq -c --argjson d "$(flag_json "${AUTO_DEPLOY:-}" AUTO_DEPLOY)" \
  --argjson p "$(flag_json "${AUTO_PREVIEW:-}" AUTO_PREVIEW)" --arg kind "$kind" \
  --argjson same "$([ "$before_is_git" = "$after_is_git" ] && echo true || echo false)" \
  --argjson to_git "$after_is_git" '
  {auto_deploy: (if $kind == "application" and ($to_git | not) then false
                 elif $d == null then (if $same then (.auto_deploy // false) else false end)
                 else $d end),
   auto_preview: (if $p == null then (if $same then (.auto_preview // false) else false end) else $p end)}' "$1")"

if [ "$kind" = job ]; then
  kept='{id, name, description, icon_uri, environment: .environment.id, cpu, memory, gpu,
         ephemeral_storage_in_gib, cpu_architecture, max_nb_restart, max_duration_seconds, port,
         healthchecks, schedule,
         annotations_groups: ((.annotations_groups // []) | map(.id) | sort),
         labels_groups: ((.labels_groups // []) | map(.id) | sort)}'
  summary="id, name, environment, resources, restart and duration limits, health checks, schedule, groups"
else
  kept='{id, name, description, icon_uri, environment: .environment.id, cpu, memory, gpu,
         min_running_instances, max_running_instances, ephemeral_storage_in_gib, cpu_architecture,
         arguments, entrypoint, healthchecks, autoscaling,
         ports: ((.ports // []) | map(with_entries(select(.value != null))) | sort_by(.id)),
         storage: ((.storage // []) | sort_by(.id)),
         annotations_groups: ((.annotations_groups // []) | map(.id) | sort),
         labels_groups: ((.labels_groups // []) | map(.id) | sort)}'
  summary="id, name, environment, resources, instances, arguments, entrypoint, health checks, autoscaling, ports, volumes, groups"
fi
if [ "$before_is_git" = true ] && [ "$after_is_git" = true ]; then
  kept="$kept + {build_settings}"
  summary="$summary, build settings"
fi
kept="$kept + {auto_deploy: (.auto_deploy // false), auto_preview: (.auto_preview // false)}"

diff_out="$(diff <(jq -S --argjson f "$expected_flags" "$kept + \$f" "$1") <(jq -S "$kept" "$2") || true)"
if [ -z "$diff_out" ]; then
  echo "kept: $summary; auto-deploy and preview flags as chosen"
  exit 0
fi
echo "changed fields (< before, > after):"
echo "$diff_out"
exit 1
