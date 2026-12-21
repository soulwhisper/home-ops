set lazy
set positional-arguments
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

TICKETS_REPO := 'soulwhisper/homelab-tickets'
# justfile_directory() in a module is the root justfile's dir (repo root).
GITEA_DIR := justfile_directory() / "infrastructure/gitea"

[private]
default:
  @just --list {{module_path()}}

# Token: $GITEA_TOKEN_FILE (default ~/gitea_tickets.key), else 1Password
# gitea.pat_tickets. Printed only to the caller's pipe, never logged.
[private]
[script]
_token:
  file="${GITEA_TOKEN_FILE:-$HOME/gitea_tickets.key}"
  if [[ -r "$file" ]]; then
    tr -d '[:space:]' < "$file"
  else
    just infra _op_get_secret gitea pat_tickets
  fi

[doc('Sync skills/ and workflows/ into the homelab-tickets repo (learnings/ untouched)')]
[script]
sync:
  base="${GITEA_URL:-http://nas.homelab.internal:9003}"
  case "$base" in
    http://*|https://*) ;;
    *) echo 'Gitea sync requires an HTTP or HTTPS URL.' >&2; exit 1 ;;
  esac
  remote="${base%/}/{{TICKETS_REPO}}.git"
  src="{{GITEA_DIR}}"
  changes=$(git -C "$src" status --porcelain --untracked-files=all -- skills workflows)
  if [[ -n "$changes" ]]; then
    echo 'Commit changes in infrastructure/gitea/skills and workflows before syncing.' >&2
    exit 1
  fi
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  # Sync the exact commit named below, never ignored files or concurrent edits.
  revision=$(git -C "$src" rev-parse --short HEAD)
  git -C "$src" archive "$revision" -- skills workflows | tar -x -C "$work"

  token="$(just gitea _token)"
  : "${token:?empty Gitea token}"
  # Scope the transient PAT to this repository and never forward it on redirects.
  export GIT_TERMINAL_PROMPT=0 GIT_CONFIG_COUNT=2 \
    GIT_CONFIG_KEY_0="http.$remote.extraHeader" GIT_CONFIG_VALUE_0="Authorization: token $token" \
    GIT_CONFIG_KEY_1=http.followRedirects GIT_CONFIG_VALUE_1=false
  diagnostic=$(git ls-remote "$remote" 2>&1 >"$work/refs") || {
    status=$?
    printf 'Could not list Gitea refs (git ls-remote exit %s): %s\n' "$status" "${diagnostic//"$token"/[redacted]}" >&2
    exit "$status"
  }
  if grep -q $'\trefs/heads/main$' "$work/refs"; then
    git clone --quiet --depth 1 --branch main "$remote" "$work/repo"
  elif [[ -s "$work/refs" ]]; then
    echo 'Gitea repository has refs but no main branch; refusing to create unrelated history.' >&2
    exit 1
  else
    git init --quiet --initial-branch main "$work/repo"
    git -C "$work/repo" remote add origin "$remote"
  fi
  cd "$work/repo"
  # Replace only the managed trees in the temporary checkout, never learnings/.
  git rm --quiet -r --ignore-unmatch -- skills .gitea/workflows
  mkdir -p .gitea
  mv "$work/skills" skills
  mv "$work/workflows" .gitea/workflows
  git add skills .gitea/workflows
  if git diff --cached --quiet; then
    echo "✅ homelab-tickets already in sync"
    exit 0
  fi
  git -c user.name="home-ops sync" -c user.email="ai-ops@noirprime.com" \
    commit --quiet -m "sync: skills + workflows from home-ops@$revision"
  git push --quiet origin HEAD:main
  echo "✅ synced homelab-tickets: $(git log --oneline -1)"
