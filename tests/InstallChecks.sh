#!/bin/zsh
set -eu
repo_dir=${0:A:h:h}
fixture=$(mktemp -d /tmp/mobli-install-checks.XXXXXX)
trap 'rm -rf "$fixture"' EXIT

HOME="$fixture/home" /bin/zsh "$repo_dir/scripts/install-app.sh"
destination="$fixture/home/Applications/Mobli.app"
[[ -L "$destination" ]]
[[ "$(readlink "$destination")" == "$repo_dir/Mobli.app" ]]

mkdir -p "$fixture/other"
existing="$fixture/other/Mobli.app"
mkdir -p "$existing"
HOME="$fixture/home" /bin/zsh "$repo_dir/scripts/install-app.sh" "$existing"
[[ -L "$existing" ]]
[[ "$(readlink "$existing")" == "$repo_dir/Mobli.app" ]]
[[ "$(find "$fixture/other" -maxdepth 1 -type d -name 'Mobli.app.backup.*' -print -quit)" == "$fixture/other"/Mobli.app.backup.* ]]

print 'Canonical Mobli install link checks passed'
