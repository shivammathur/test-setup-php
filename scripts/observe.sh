#!/usr/bin/env bash
for i in {1..28}; do
  sleep 10
  {
    date -u
    ps -ax -o pid=,ppid=,etime=,pcpu=,comm= |grep -Ei '(make|clang|brew|curl|ruby|cc1|configure|phpize|git-remote)' |head -12
    ps -ax -o command= |grep -Eo '(build[.]rb|[[:alnum:]@_.+-]+[.]rb( |$)|/private/tmp/[a-z0-9_+@.-]+-[0-9]{8}[^ /]*)'|sort -u|head -18
    if [[ -d "$HOME/Library/Logs/Homebrew" ]]; then ls -1t "$HOME/Library/Logs/Homebrew" |head -6; fi
  } >> "$RUNNER_TEMP/tap-processes.log"
done
