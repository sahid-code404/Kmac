#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${ROOT_DIR}/src"
BACKUP=0

if [[ "${1:-}" == "--backup" ]]; then
  BACKUP=1
elif [[ -n "${1:-}" ]]; then
  echo "Usage: $0 [--backup]" >&2
  exit 1
fi

REPOS=(
  "kdecoration:Plasma/6.8"
  "breeze:Plasma/6.8"
  "kwin:Plasma/6.8"
  "plasma-workspace:Plasma/6.8"
  "systemsettings:Plasma/6.8"
  "plasma-desktop:Plasma/6.8"
  "plasma-systemmonitor:Plasma/6.8"
  "dolphin:release/26.12"
  "konsole:release/26.12"
)

echo "Checking all repositories under ${SRC_DIR}..."
for entry in "${REPOS[@]}"; do
  repo="${entry%%:*}"
  base="${entry#*:}"
  dir="${SRC_DIR}/${repo}"

  if [[ ! -d "${dir}/.git" ]]; then
    echo "ERROR: missing git repository: ${dir}" >&2
    exit 1
  fi

  if ! git -C "${dir}" remote get-url upstream >/dev/null 2>&1; then
    echo "ERROR: ${repo} is missing 'upstream' remote" >&2
    exit 1
  fi

  if [[ -n "$(git -C "${dir}" status --porcelain)" ]]; then
    echo "ERROR: ${repo} has uncommitted changes; commit or stash before syncing" >&2
    exit 1
  fi

  current_branch="$(git -C "${dir}" rev-parse --abbrev-ref HEAD)"
  if [[ "${current_branch}" != "kmac" ]]; then
    echo "ERROR: ${repo} is on branch '${current_branch}', expected 'kmac'" >&2
    exit 1
  fi
done

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
CHANGED_REPOS=()

echo "All repositories are clean and on branch 'kmac'. Syncing with upstream..."
printf "\n%-22s %-14s %-12s %-12s %s\n" "REPO" "BASE" "BEFORE" "AFTER" "STATUS"
for entry in "${REPOS[@]}"; do
  repo="${entry%%:*}"
  base="${entry#*:}"
  dir="${SRC_DIR}/${repo}"

  before="$(git -C "${dir}" rev-parse --short HEAD)"
  git -C "${dir}" fetch upstream "${base}" --quiet

  # Optional local backup tag before rebasing (never pushed automatically).
  if [[ "${BACKUP}" -eq 1 ]]; then
    git -C "${dir}" tag "kmac-backup-${TIMESTAMP}" HEAD
  fi

  # Keep local base branch fast-forwarded if it exists (not checked out).
  if git -C "${dir}" show-ref --verify --quiet "refs/heads/${base}"; then
    local_base="$(git -C "${dir}" rev-parse "refs/heads/${base}")"
    remote_base="$(git -C "${dir}" rev-parse "refs/remotes/upstream/${base}")"
    if [[ "${local_base}" != "${remote_base}" ]] && git -C "${dir}" merge-base --is-ancestor "${local_base}" "${remote_base}"; then
      git -C "${dir}" update-ref "refs/heads/${base}" "${remote_base}"
    fi
  fi

  if git -C "${dir}" rebase "upstream/${base}" --quiet; then
    after="$(git -C "${dir}" rev-parse --short HEAD)"
    if [[ "${before}" == "${after}" ]]; then
      status="up-to-date"
    else
      status="rebased"
      CHANGED_REPOS+=("${repo}")
    fi
    printf "%-22s %-14s %-12s %-12s %s\n" "${repo}" "${base}" "${before}" "${after}" "${status}"
  else
    echo "ERROR: rebase failed in ${repo} onto upstream/${base}. Resolve conflicts in ${dir} and re-run." >&2
    exit 1
  fi
done

echo ""
if [[ "${#CHANGED_REPOS[@]}" -eq 0 ]]; then
  echo "All repositories are already up to date. No rebuild needed."
else
  echo "Rebuild changed repositories with:"
  echo "  kde-builder --no-metadata --no-src ${CHANGED_REPOS[*]}"
  echo "Then redeploy the isolated session with:"
  echo "  sudo ./scripts/deploy-session.sh"
  echo "And push updated 'kmac' branches with:"
  for repo in "${CHANGED_REPOS[@]}"; do
    echo "  git -C src/${repo} push --force-with-lease"
  done
fi
