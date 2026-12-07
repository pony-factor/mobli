#!/bin/zsh
set -eu
repo_dir=${0:A:h:h}
installed_app=$1
fixture=$(mktemp -d /tmp/mobli-update-checks.XXXXXX)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/source" "$fixture/cache"
for input in Sources Assets scripts AppIcon.icns build-app.sh; do
  ditto "$repo_dir/$input" "$fixture/source/$input"
done
# Both architectures must embed the classic-era Montserrat fallback and its license.
cmp "$repo_dir/Assets/Fonts/Montserrat-Bold.ttf" "$installed_app/Contents/Resources/Fonts/Montserrat-Bold.ttf"
cmp "$repo_dir/Assets/Fonts/OFL.txt" "$installed_app/Contents/Resources/Fonts/OFL.txt"
for weight in Regular Medium SemiBold; do
  cmp "$repo_dir/Assets/Fonts/Montserrat-$weight.otf" "$installed_app/Contents/Resources/Fonts/Montserrat-$weight.otf"
done
[[ "$(/usr/libexec/PlistBuddy -c 'Print :ATSApplicationFontsPath' "$installed_app/Contents/Info.plist")" == "Fonts/" ]]
app="$fixture/Installed.app"
ditto "$installed_app" "$app"
touch "$fixture/cache/last-remote-check"
run_update() { /bin/zsh "$repo_dir/scripts/auto-update.sh" "$1" "$app" "$fixture/source" "$fixture/cache"; }
run_update_without_swift() { PATH="$fixture/bin:/usr/bin:/bin" /bin/zsh "$repo_dir/scripts/auto-update.sh" "$1" "$app" "$fixture/source" "$fixture/cache"; }
fingerprint() { /usr/libexec/PlistBuddy -c 'Print :LauncherSourceFingerprint' "$1/Contents/Info.plist"; }
original=$(fingerprint "$app")
run_update prepare
[[ ! -d "$fixture/cache/ready.app" ]]
print '\n// Automatic update fixture.' >> "$fixture/source/Sources/Activity.swift"
run_update prepare
[[ -d "$fixture/cache/ready.app" ]]
[[ "$(fingerprint "$app")" == "$original" ]]
updated=$(fingerprint "$fixture/cache/ready.app")
[[ "$updated" != "$original" ]]
run_update install
[[ ! -d "$fixture/cache/ready.app" ]]
[[ "$(fingerprint "$app")" == "$updated" ]]
codesign --verify --deep --strict "$app"
# A Git pull can update the tracked bundle before it reaches an installed copy.
# Reuse that signed bundle even when the user has no Swift command-line tools.
ditto "$installed_app" "$app"
rm -f "$fixture/cache/installed-local-fingerprint" "$fixture/cache/ready-local-fingerprint"
/bin/zsh "$fixture/source/build-app.sh" "$fixture/source/Mobli.app"
mkdir -p "$fixture/bin"
print '#!/bin/zsh
exit 99' > "$fixture/bin/xcrun"
chmod +x "$fixture/bin/xcrun"
run_update_without_swift prepare
[[ -d "$fixture/cache/ready.app" ]]
[[ "$(fingerprint "$fixture/cache/ready.app")" == "$updated" ]]
run_update install
[[ "$(fingerprint "$app")" == "$updated" ]]
codesign --verify --deep --strict "$app"
# A build finishing after quit must be consumed on the next startup. Startup
# waits for the previous updater instead of racing its cache/bundle writes.
ditto "$app" "$fixture/cache/ready.app"
/usr/bin/shlock -f "$fixture/cache/update.lock" -p $$
run_update startup &
startup_pid=$!
/bin/sleep 0.2
/bin/kill -0 "$startup_pid"
[[ -d "$fixture/cache/ready.app" ]]
rm "$fixture/cache/update.lock"
wait "$startup_pid"
[[ ! -d "$fixture/cache/ready.app" ]]
[[ ! -f "$fixture/cache/update.lock" ]]
[[ "$(fingerprint "$app")" == "$updated" ]]
# Recover locks left by an updater that died, and reject obsolete local builds.
print '2147483647' > "$fixture/cache/update.lock"
ditto "$app" "$fixture/cache/ready.app"
print 'obsolete-local-build' > "$fixture/cache/ready-local-fingerprint"
run_update startup
[[ ! -d "$fixture/cache/ready.app" ]]
[[ ! -f "$fixture/cache/update.lock" ]]
[[ "$(fingerprint "$app")" == "$updated" ]]
# Simulate an older checkout beside a newly installed published app. It must
# stay unchanged until the local source actually changes again.
ditto "$repo_dir/Sources/Activity.swift" "$fixture/source/Sources/Activity.swift"
/bin/zsh "$repo_dir/scripts/source-fingerprint.sh" "$fixture/source" > "$fixture/cache/installed-local-fingerprint"
run_update prepare
[[ ! -d "$fixture/cache/ready.app" ]]
[[ "$(fingerprint "$app")" == "$updated" ]]
# Reject an incomplete/corrupted candidate and preserve the installed bundle.
ditto "$app" "$fixture/cache/ready.app"
print 'corruption' >> "$fixture/cache/ready.app/Contents/MacOS/RepositoryLauncher"
if run_update install; then
  print 'Corrupted update was accepted' >&2
  exit 1
fi
[[ "$(fingerprint "$app")" == "$updated" ]]
codesign --verify --deep --strict "$app"
print 'Automatic update preparation, quit/startup installation, cross-session locking, stale-build rejection, downgrade protection, and failed-update preservation passed'
