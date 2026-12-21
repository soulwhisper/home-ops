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
  @just --list gitea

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
  base="${GITEA_URL:-ssh://git@nas.homelab.internal:9004}"
  remote="${base%/}/{{TICKETS_REPO}}.git"
  export GIT_TERMINAL_PROMPT=0
  case "$base" in
    ssh://*) ;;
    https://*)
      token="$(just gitea _token)"
      : "${token:?empty Gitea token}"
      basic="$(printf 'oauth2:%s' "$token" | base64 | tr -d '\n')"
      # Limit the ephemeral header to this repository, without following redirects.
      export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0="http.$remote.extraHeader" \
        GIT_CONFIG_VALUE_0="Authorization: Basic $basic" \
        GIT_CONFIG_KEY_1=http.followRedirects GIT_CONFIG_VALUE_1=false
      ;;
    *)
      echo 'Gitea sync requires SSH or HTTPS. Unset GITEA_URL to use NAS SSH.' >&2
      exit 1
      ;;
  esac
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  if diagnostic=$(git ls-remote --exit-code --heads "$remote" main 2>&1 >/dev/null); then
    git clone --quiet --depth 1 --branch main "$remote" "$work/repo"
  else
    status=$?
    if [[ "$status" != 2 ]]; then
      if [[ "$base" == https://* ]]; then
        diagnostic="${diagnostic//"$basic"/[redacted]}"
        diagnostic="${diagnostic//"$token"/[redacted]}"
      fi
      printf 'Could not check the Gitea main branch (git ls-remote exit %s): %s\n' "$status" "$diagnostic" >&2
      exit "$status"
    fi
    git init --quiet --initial-branch main "$work/repo"
    git -C "$work/repo" remote add origin "$remote"
  fi
  cd "$work/repo"
  # Mirror only the two tracked dirs. No --delete outside them: learnings/
  # is written by the lessons workflow and must never be touched by sync.
  mkdir -p skills .gitea/workflows
  rsync -a --delete --exclude '__pycache__' "{{GITEA_DIR}}/skills/" skills/
  rsync -a --delete --exclude '__pycache__' "{{GITEA_DIR}}/workflows/" .gitea/workflows/
  git add skills .gitea/workflows
  if git diff --cached --quiet; then
    echo "✅ homelab-tickets already in sync"
    exit 0
  fi
  git -c user.name="home-ops sync" -c user.email="ai-ops@noirprime.com" \
    commit --quiet -m "sync: skills + workflows from home-ops@$(git -C "{{GITEA_DIR}}" rev-parse --short HEAD)"
  git push --quiet origin HEAD:main
  echo "✅ synced homelab-tickets: $(git log --oneline -1)"
