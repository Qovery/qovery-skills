#!/usr/bin/env bash
# Prints every setting that a source switch must keep but that differs between two GET responses of one service.
set -euo pipefail

if [ "$#" -ne 2 ]; then
  cat >&2 <<'EOF'
usage: [AUTO_DEPLOY=true|false] [AUTO_PREVIEW=true|false] check-kept-fields.sh BEFORE_JSON AFTER_JSON
  two GET responses of the same service: application/{id}, container/{id} or job/{id}
  AUTO_DEPLOY, AUTO_PREVIEW  the values given to --auto-deploy and --auto-preview; leave one unset
                             only when its flag was left out: the stored value must then be kept
EOF
  exit 2
fi
command -v jq >/dev/null || { echo "jq is required" >&2; exit 2; }

for file in "$1" "$2"; do
  jq -e '.source | type == "object"' "$file" >/dev/null \
    || { echo "$file holds no \`source\`: save the GET response of the service" >&2; exit 2; }
done

kind="$(jq -r '.service_type // "CONTAINER"' "$1")"
[ "$kind" = "$(jq -r '.service_type // "CONTAINER"' "$2")" ] || { echo "the two files are not the same kind of service" >&2; exit 2; }

common='{id, name, description, icon_uri, environment: .environment.id, cpu, memory, gpu,
         ephemeral_storage_in_gib, cpu_architecture, healthchecks,
         annotations_groups: ((.annotations_groups // []) | map(.id) | sort),
         labels_groups: ((.labels_groups // []) | map(.id) | sort)}'
case "$kind" in
  APPLICATION|CONTAINER)
    git_source='.source.git_repository'
    kept="$common + {min_running_instances, max_running_instances, arguments, entrypoint, autoscaling,
       ports: ((.ports // []) | map(with_entries(select(.value != null))) | sort_by(.id)),
       storage: ((.storage // []) | sort_by(.id))}"
    kept_names='id, name, environment, resources, instances, arguments, entrypoint, health checks, autoscaling, ports, volumes, groups'
    ;;
  JOB)
    git_source='.source.docker'
    git_only=', dockerfile_raw: .source.docker.dockerfile_raw'
    kept="$common + {job_type, max_nb_restart, max_duration_seconds, port, schedule}"
    kept_names='id, name, environment, resources, restarts, duration, port, schedule, health checks, groups'
    ;;
  *) echo "a $kind service has no source to switch" >&2; exit 2 ;;
esac

before_is_git="$(jq -r "$git_source != null" "$1")"
after_is_git="$(jq -r "$git_source != null" "$2")"

# Build settings and the target build stage exist only on a Git source, and the switch command has no flag for them.
if [ "$before_is_git" = true ] && [ "$after_is_git" = true ]; then
  kept="$kept + {build_settings, docker_target_build_stage: $git_source.docker_target_build_stage${git_only:-}}"
  kept_names="$kept_names, build settings, target build stage"
fi
kept="$kept + {auto_deploy: (.auto_deploy // false), auto_preview: (.auto_preview // false)}"

flag_json() {
  case "${1:-}" in
    '') echo null ;;
    true|false) echo "$1" ;;
    *) echo "$2 must be true or false" >&2; exit 2 ;;
  esac
}
auto_deploy="$(flag_json "${AUTO_DEPLOY:-}" AUTO_DEPLOY)"
auto_preview="$(flag_json "${AUTO_PREVIEW:-}" AUTO_PREVIEW)"
# The API refuses auto-deploy on an application that runs an image: the switch command turns it off.
image_application="$([ "$kind" = APPLICATION ] && [ "$after_is_git" = false ] && echo true || echo false)"
expected_flags="$(jq -c --argjson d "$auto_deploy" --argjson p "$auto_preview" --argjson off "$image_application" '
  {auto_deploy: (if $d != null then $d elif $off then false else (.auto_deploy // false) end),
   auto_preview: (if $p != null then $p else (.auto_preview // false) end)}' "$1")"

kept_before="$(jq -S --argjson f "$expected_flags" "$kept + \$f" "$1")" || { echo "cannot read the kept settings of $1" >&2; exit 2; }
kept_after="$(jq -S "$kept" "$2")" || { echo "cannot read the kept settings of $2" >&2; exit 2; }
diff_out="$(diff <(echo "$kept_before") <(echo "$kept_after") || true)"
if [ -z "$diff_out" ]; then
  echo "kept: $kept_names; auto-deploy and preview flags as chosen"
  exit 0
fi
echo "changed fields (< before, > after):"
echo "$diff_out"
exit 1
