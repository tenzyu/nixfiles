# Nix owns metadata; fzf selects, rg finds line hints, bat previews.
choose_feature() {
  jq -r 'to_entries[] | [.key, .value.configuration,
    (.value.user // "-"), .value.scope, .value.feature,
    (if .value.enabled then "enabled" else "disabled" end)] | @tsv' |
    fzf --no-multi --delimiter=$'\t' --with-nth=2.. \
      --header='HOST/CONFIG  USER  SCOPE  FEATURE  EFFECTIVE' --prompt='Feature> '
}

origin_selector() {
  jq -r '
    (if .scope == "system" then ["nixos", .configuration, "system", .feature]
     elif .scope == "home" then ["nixos", .configuration, "home", .user, .feature]
     else ["standalone", .configuration, .feature] end)
    | map(@json) | join(".")'
}

repo_source() {
  local absolute
  git --literal-pathspecs ls-files --error-unmatch -- "$2" >/dev/null 2>&1 || return 1
  absolute=$(realpath -e -- "$2") || return 1
  [[ "$absolute" == "$1/"* && -f "$absolute" ]]
}

choose_source() {
  local root=$1 row=$2 native=$3 kind file candidates
  candidates=$(jq -r --argjson native "$native" '
    (.sources + {effective: $native.files}) | to_entries[]
    | .key as $kind | .value[] | [$kind, .] | @tsv' <<< "$row") || return
  candidates=$(while IFS=$'\t' read -r kind file; do
    if repo_source "$root" "$file"; then printf '%s\t%s\n' "$kind" "$file"; fi
  done <<< "$candidates")
  if [[ -z "$candidates" ]]; then
    echo 'No repository-owned source location; inspect native metadata above.' >&2
    return 1
  fi
  # shellcheck disable=SC2016
  fzf --no-multi --select-1 --delimiter=$'\t' --prompt='Source> ' \
    --header='selection / registration (conditional) / effective' \
    --preview='bat --style=numbers --color=always --line-range :200 -- {2}' <<< "$candidates"
}

choose_line() {
  local file=$1 feature=$2 class=$3 matches match status=0
  matches=$(rg -n --no-heading --no-filename --color never -F \
    -e "$feature.enable" -e "\"$feature\".enable" \
    -e "modules.$class.$feature" -e "modules.$class.\"$feature\"" -- "$file") || status=$?
  if (( status > 1 )); then return "$status"; fi
  if [[ -z "$matches" ]]; then printf '1\n'; return; fi
  # shellcheck disable=SC2016
  match=$(NIXFILES_SOURCE_FILE="$file" fzf --no-multi --select-1 --delimiter=: --prompt='Line> ' \
    --preview='bat --color=always --highlight-line {1} -- "$NIXFILES_SOURCE_FILE"' <<< "$matches") || return
  printf '%s\n' "${match%%:*}"
}

main() {
  local root rows selection row selector native source file feature class line editor
  root=$(realpath -e -- "$(git rev-parse --show-toplevel)") || return
  cd "$root"
  rows=$(nix eval --no-update-lock-file --json .#operator.features) || return
  selection=$(choose_feature <<< "$rows") || return
  row=$(jq -ce --argjson index "${selection%%$'\t'*}" '.[$index]' <<< "$rows") || return
  selector=$(origin_selector <<< "$row") || return
  native=$(nix eval --no-update-lock-file --json ".#operator.origins.$selector") || return
  printf 'Native surviving definition locations (including synthetic/default origins):\n' >&2
  jq -r '.locations[]' <<< "$native" >&2
  source=$(choose_source "$root" "$row" "$native") || return
  file=${source#*$'\t'}
  repo_source "$root" "$file" || return 1
  feature=$(jq -er '.feature' <<< "$row") || return
  class=$(jq -er '.moduleClass' <<< "$row") || return
  line=$(choose_line "$file" "$feature" "$class") || return
  editor=${NIXFILES_EDITOR:-${VISUAL:-${EDITOR:-nvim}}}
  if ! command -v "$editor" >/dev/null; then
    printf 'Source: %s:%s\nSet NIXFILES_EDITOR to a vi-compatible editor executable.\n' "$file" "$line" >&2
    return 1
  fi
  # Revalidate after the line selector as well as before preview.
  repo_source "$root" "$file" || return 1
  exec "$editor" "+$line" -- "$file"
}

main
