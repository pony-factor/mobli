#!/bin/zsh
# Install a stable user-facing link to the tracked bundle.
set -eu

source_dir=${0:A:h:h}
source_app="$source_dir/Mobli.app"
destination=${1:-"$HOME/Applications/Mobli.app"}

[[ -d "$source_app" ]] || {
  print -u2 "Missing compiled app: $source_app"
  exit 1
}

mkdir -p "${destination:h}"

if [[ -L "$destination" && "$(readlink "$destination")" == "$source_app" ]]; then
  print "Already linked: $destination"
  exit 0
fi

if [[ -e "$destination" || -L "$destination" ]]; then
  backup="${destination}.backup.$(date +%Y%m%d%H%M%S).$$"
  mv "$destination" "$backup"
  print "Moved existing app to $backup"
fi

ln -s "$source_app" "$destination"
print "Linked $destination -> $source_app"
