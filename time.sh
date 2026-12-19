#!/usr/bin/env bash
set -eu
cd "$GITHUB_WORKSPACE"
id=$1
shift
[[ "$*" = "8.4 $BUILD nts" ]]
if [[ "$id" = live ]]; then
  codec=asyncstage
else
  if [[ "$id" = first ]]; then i=1; else i=$((id+1)); fi
  codec=$(sed -n "${i}p" reports/order)
fi
prefix=reports/$id
file=$(awk -v s="$IMAGE" -v b="$BUILD" 'BEGIN {
  type=(b == "release" ? "nts" : "nts-dbgsym")
  suffix=(s ~ /-arm$/ ? "_arm64" : "")
  print "/tmp/php_8.4-"type"+ubuntu"substr(s,8,5)suffix".tar.zst"
}')
sudo rm -f "$file"
printf '%s\n' "$file" > "$prefix.file"
printf '%s\n' "$codec" > "$prefix.codec"
bash profile-install.sh "$prefix" "$codec.sh" "$@"
