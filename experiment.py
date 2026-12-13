"""Modify the disposable controller only after mark.pl checks its release SHA."""
import os, sys, re
from pathlib import Path

def sub(text, match, body):
    if text.count(match) != 1:
        raise ValueError('unexpected controller: '+match[:80])
    return text.replace(match,body)

def transform(src, mode):
    src = sub(src,'profile_phase runtime.start\n','')
    src = sub(src,'"$php_bin" -n -r \'exit(0);\' || {',
              'profile_php "$php_bin" -n -r \'exit('+('43' if mode=='reject' else '0')+');\' || {')
    src = sub(src, 'profile_phase controller.inputs', r'''profile_php() {
  local rc=0
  profile_job begin first_php
  "$@" || rc=$?
  profile_job end first_php
  return "$rc"
}
observe_probe() {
  profile_job begin ruby_probe
  php_darwin_select_ruby
  profile_job end ruby_probe
}
profile_phase controller.inputs''')
    src=sub(src,'\nphp_darwin_select_ruby\n','\nobserve_probe\n')
    if mode in ('init','both'):
        src=sub(src,'\nobserve_probe\n',r'''
IFS= read -r PHP_DARWIN_RUBY <&8 || php_darwin_die 'Ruby check failed'
exec 8<&-
export PHP_DARWIN_RUBY
''')
        start='\nphp_darwin_package_context\n'
        src=sub(src,start,start+r'''exec 8< <(
  php_darwin_configure_homebrew_environment
  observe_probe
  printf '%s\n' "$PHP_DARWIN_RUBY"
)
''')
    if mode in ('lean','both'):
        src=sub(src,'[ "$(sw_vers -productVersion | cut -d. -f1)" -ge "$minimum_macos" ]',
          'macos=$(sw_vers -productVersion) || exit 1\n[ "${macos%%.*}" -ge "$minimum_macos" ]')
        src=sub(src, """wc -c < "$local_archive" | tr -d '[:space:]'""", 'wc -c < "$local_archive"')
    if mode in ('overlap','reject'):
        a=src.index('expected_runtime_version=$metadata_php_semver')
        b=src.index('PHP_DARWIN_PHASE=homebrew.dependencies',a)
        original=src[a:b]
        src=sub(src,original,'''runtime_rc=0
wait "$run_check_pid" || runtime_rc=$?
run_check_pid=
if [ "$runtime_rc" -ne 0 ]; then
  cat "$tmp_dir/runtime-check.log" >&2
  php_darwin_die 'cached PHP installation validation failed'
fi
''')
        anchor='if [ -n "$tap_pid" ] && [ ! -f "$tap_path/Formula/$formula.rb" ]; then'
        src=sub(src,anchor,'(\n'+original.split(' || php_darwin_die')[0]+'\n) > "$tmp_dir/runtime-check.log" 2>&1 &\nrun_check_pid=$!\n'+anchor)
        anchor='  php_darwin_reap_job "$missing_pid" 0'
        src=sub(src,anchor,'  if [ -n "${run_check_pid:-}" ]; then wait "$run_check_pid" 2>/dev/null || true; fi\n'+anchor)
    return src

def stage(src, mode):
    # Read-only replay on the now-populated prefix. Same archive, version and
    # omission list. Use the original installed controller up to root staging.
    body=transform(src,mode).split('\ntap_log="$tmp_dir/homebrew-tap.log"')[0]
    assert 'archive_roots_file="$tmp_dir/archive-paths.txt"' in body
    return 'profile_job() { :; }\nprofile_phase() { :; }\n'+body+r'''
printf '%s\n' "$PHP_DARWIN_RUBY" "$brew_prefix" "$frame_plan" "$arch" "$minimum_macos" > "$OUT/result"
mv "$archive_roots_file" "$OUT/roots" || exit 1
rmdir "$tmp_dir" || exit 1
'''
if __name__=='__main__':
    root=Path(sys.argv[1])
    target=root/'controller.sh'
    src=target.read_text()
    for kind in ['control','init','lean','both']:
        (root/('replay-'+kind+'.sh')).write_text(stage(src,kind))
    target.write_text(transform(src,os.environ['TREATMENT']))
    (root/'omit').write_text(os.environ.get('PHP_DARWIN_OMITTED_KEGS',''))
