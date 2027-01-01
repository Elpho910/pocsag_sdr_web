#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
target=${UI_TARGET_DIR:-/var/www/pager-ui}
backup_root=${UI_BACKUP_DIR:-/var/backups}
base_url=${UI_BASE_URL:-http://localhost:8000}

# Overrides permit an unprivileged, isolated staging run, not a partial deployment.
if (( EUID != 0 )) && [[ -z ${UI_TARGET_DIR:-} || -z ${UI_BACKUP_DIR:-} ]]; then
  echo "Run as root, or set both staging directories" >&2
  exit 1
fi

for file in index.html favicon.svg; do
  [[ -f "$repo_dir/web/$file" ]] || { echo "Missing source: $file" >&2; exit 1; }
done
[[ -d "$target" ]] || { echo "Missing target directory: $target" >&2; exit 1; }

umask 077
mkdir -p "$backup_root"
backup=$(mktemp -d "$backup_root/pager-ui.XXXXXXXX")
stage=$(mktemp -d "$target/.pager-ui.XXXXXXXX")
changed=0
cleanup() {
  status=$?
  trap - EXIT
  if (( status != 0 && changed )); then
    echo "Update failed; restoring previous UI from $backup" >&2
    for file in index.html favicon.svg; do
      if [[ -e "$backup/$file.present" ]]; then
        if ! cp -p -- "$backup/$file" "$stage/$file.restore" || ! mv -f -- "$stage/$file.restore" "$target/$file"; then
          echo "Rollback failed for $file; backup retained at $backup" >&2
        fi
      else
        rm -f -- "$target/$file" || echo "Rollback failed for $file" >&2
      fi
    done
  fi
  rm -rf -- "$stage"
  exit "$status"
}
trap cleanup EXIT

for file in index.html favicon.svg; do
  if [[ -e "$target/$file" || -L "$target/$file" ]]; then
    [[ -f "$target/$file" && ! -L "$target/$file" ]] || { echo "Unsafe target: $file" >&2; exit 1; }
    cp -p -- "$target/$file" "$backup/$file"
    : > "$backup/$file.present"
  fi
  install -m 644 -- "$repo_dir/web/$file" "$stage/$file"
done

changed=1
for file in index.html favicon.svg; do
  mv -f -- "$stage/$file" "$target/$file"
done
for file in index.html favicon.svg; do
  curl --fail --silent --show-error --noproxy '*' --max-time 10 "$base_url/$file" -o "$stage/$file.served"
  cmp -s -- "$target/$file" "$stage/$file.served" || { echo "Served bytes differ: $file" >&2; exit 1; }
done
echo "UI updated; backup retained at $backup"
