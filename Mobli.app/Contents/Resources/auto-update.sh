#!/bin/zsh
# Prepare in the background; install on quit or recover a pending update on launch.
set -eu
mode=$1
app_path=$2
source_root=$3
cache_root=$4
mkdir -p "$cache_root"
ready="$cache_root/ready.app"
plist_value() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist" 2>/dev/null || true; }
if [[ "$mode" == relaunch ]]; then
  # Wait for this exact launcher process to exit before opening its replacement.
  while /bin/kill -0 "$5" 2>/dev/null; do /bin/sleep 0.1; done
  exec /usr/bin/open -n "$app_path"
fi
[[ "$mode" == prepare || "$mode" == install || "$mode" == startup ]] || exit 1
# A preparation can outlive the app that started it. Serialize all cache and
# bundle mutations across sessions; shlock also recovers locks of dead processes.
lock="$cache_root/update.lock"
until /usr/bin/shlock -f "$lock" -p $$; do
  [[ "$mode" == startup ]] || exit 0
  /bin/sleep 0.1
done
work=""
replacement=""
trap '[[ -z "$work" ]] || rm -rf "$work"; [[ -z "$replacement" ]] || rm -rf "$replacement"; rm -f "$lock"' EXIT
if [[ "$mode" == install || "$mode" == startup ]]; then
  [[ -d "$ready" ]] || exit 0
  # A queued local build may have become stale while the launcher was closed.
  if [[ -f "$cache_root/ready-local-fingerprint" && -f "$source_root/scripts/source-fingerprint.sh" ]]; then
    current=$(/bin/zsh "$source_root/scripts/source-fingerprint.sh" "$source_root")
    if [[ "$(<"$cache_root/ready-local-fingerprint")" != "$current" ]]; then
      rm -rf "$ready"
      rm -f "$cache_root/ready-local-fingerprint"
      exit 0
    fi
  fi
  /usr/bin/codesign --verify --deep --strict "$ready"
  [[ "$(plist_value "$ready" CFBundleIdentifier)" == studio.repository-launcher ]] || exit 1
  # Copy to the same filesystem before swapping; retain the old app if the swap fails.
  replacement=$(mktemp -d "${app_path:h}/.launcher-update.XXXXXX")
  /usr/bin/ditto "$ready" "$replacement/new.app"
  /usr/bin/codesign --verify --deep --strict "$replacement/new.app"
  if [[ -f "$source_root/scripts/source-fingerprint.sh" ]]; then
    /bin/zsh "$source_root/scripts/source-fingerprint.sh" "$source_root" > "$replacement/source-fingerprint"
  fi
  mv "$app_path" "$replacement/old.app"
  if ! mv "$replacement/new.app" "$app_path"; then
    mv "$replacement/old.app" "$app_path"
    exit 1
  fi
  if [[ -f "$replacement/source-fingerprint" ]]; then
    mv "$replacement/source-fingerprint" "$cache_root/installed-local-fingerprint"
  fi
  rm -rf "$ready"
  rm -f "$cache_root/ready-local-fingerprint"
  exit 0
fi
[[ "$mode" == prepare ]] || exit 1
work=$(mktemp -d "$cache_root/check.XXXXXX")
installed=$(plist_value "$app_path" LauncherSourceFingerprint)
if [[ -f "$source_root/scripts/source-fingerprint.sh" ]]; then
  current=$(/bin/zsh "$source_root/scripts/source-fingerprint.sh" "$source_root")
  observed="$installed"
  if [[ -f "$cache_root/installed-local-fingerprint" ]]; then
    observed=$(<"$cache_root/installed-local-fingerprint")
  fi
  if [[ -f "$cache_root/ready-local-fingerprint" && "$(<"$cache_root/ready-local-fingerprint")" != "$current" ]]; then
    rm -rf "$ready"
    rm -f "$cache_root/ready-local-fingerprint"
  fi
  if [[ "$current" != "$installed" && "$current" != "$observed" ]]; then
    local_source_changed=true
    if [[ -d "$ready" && "$(plist_value "$ready" LauncherSourceFingerprint)" == "$current" ]]; then exit 0; fi
    # A Git update may already have brought the universal tracked bundle into
    # the checkout. Reuse it so an installed copy can follow Git without
    # requiring Swift command-line tools.
    local_candidate="$source_root/Mobli.app"
    if [[ -d "$local_candidate" && "$(plist_value "$local_candidate" LauncherSourceFingerprint)" == "$current" && "$(plist_value "$local_candidate" CFBundleIdentifier)" == studio.repository-launcher ]] && /usr/bin/codesign --verify --deep --strict "$local_candidate"; then
      rm -rf "$ready"
      /usr/bin/ditto "$local_candidate" "$ready"
      print -r -- "$current" > "$cache_root/ready-local-fingerprint"
      exit 0
    fi
    # A source checkout is optional for published installs. If a local build
    # is unavailable (for example, Swift is not installed), continue to the
    # published-bundle check below instead of abandoning the update.
    if /bin/zsh "$source_root/build-app.sh" "$work/new.app"; then
      # Do not publish a build if files changed during compilation.
      [[ "$current" == "$(/bin/zsh "$source_root/scripts/source-fingerprint.sh" "$source_root")" ]] || exit 0
      rm -rf "$ready"
      mv "$work/new.app" "$ready"
      print -r -- "$current" > "$cache_root/ready-local-fingerprint"
      exit 0
    fi
    rm -rf "$work/new.app"
  fi
fi
# Poll the published bundle at most every fifteen minutes, without pulling or
# altering the user's repository. A failed/offline check keeps the current app.
if [[ -f "$cache_root/last-remote-check" ]]; then
  age=$(( $(date +%s) - $(stat -f %m "$cache_root/last-remote-check") ))
  (( age >= 900 )) || exit 0
fi
touch "$cache_root/last-remote-check"
catalog="$cache_root/catalog.git"
[[ -d "$catalog" ]] || /usr/bin/git init --bare "$catalog" >/dev/null
GIT_TERMINAL_PROMPT=0 /usr/bin/git -c http.lowSpeedLimit=1 -c http.lowSpeedTime=30 --git-dir="$catalog" fetch --quiet https://github.com/pony-factor/mobli.git main:refs/heads/published
published_app=Mobli.app
# Accept builds published before the app was renamed.
if ! /usr/bin/git --git-dir="$catalog" cat-file -e "published:$published_app" 2>/dev/null; then
  published_app='Repository Launcher.app'
fi
/usr/bin/git --git-dir="$catalog" archive published "$published_app" | /usr/bin/tar -x -C "$work"
candidate="$work/$published_app"
revision=$(plist_value "$candidate" LauncherSourceRevision)
baseline=$(plist_value "$app_path" LauncherSourceRevision)
fingerprint=$(plist_value "$candidate" LauncherSourceFingerprint)
[[ -n "$fingerprint" && "$fingerprint" != "$installed" && -n "$baseline" && -n "$revision" ]] || exit 0
# A failed local rebuild must not let a published build overwrite uncommitted
# source changes. A clean Git update is safe only when the published bundle
# was built from that exact source fingerprint.
if [[ "${local_source_changed:-false}" == true ]]; then
  [[ "${fingerprint}" == "${current:-}" ]] || exit 0
  if [[ -d "$source_root/.git" || -f "$source_root/.git" ]]; then
    /usr/bin/git -C "$source_root" diff --quiet HEAD -- Sources Assets AppIcon.icns build-app.sh scripts || exit 0
    [[ -z "$(/usr/bin/git -C "$source_root" ls-files --others --exclude-standard -- Sources Assets scripts)" ]] || exit 0
  fi
fi
# Locally modified builds take precedence until those changes are published.
if [[ "$(plist_value "$app_path" LauncherSourceClean)" != true ]]; then
  # Once local edits have been committed, their commit becomes the baseline;
  # only a published descendant may replace that development build.
  [[ "${current:-}" == "$installed" ]] || exit 0
  /usr/bin/git -C "$source_root" diff --quiet HEAD -- Sources Assets AppIcon.icns build-app.sh scripts || exit 0
  [[ -z "$(/usr/bin/git -C "$source_root" ls-files --others --exclude-standard -- Sources Assets scripts)" ]] || exit 0
  baseline=$(/usr/bin/git -C "$source_root" rev-parse HEAD)
fi
[[ "$revision" != "$baseline" ]] || exit 0
/usr/bin/git --git-dir="$catalog" merge-base --is-ancestor "$baseline" "$revision" || exit 0
/usr/bin/codesign --verify --deep --strict "$candidate"
[[ "$(plist_value "$candidate" CFBundleIdentifier)" == studio.repository-launcher ]] || exit 1
rm -rf "$ready"
mv "$candidate" "$ready"
rm -f "$cache_root/ready-local-fingerprint"
