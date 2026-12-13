"""Apply one runtime treatment to a hash-checked test controller."""
import os,sys
from pathlib import Path
def sub(text, match, body):
    if text.count(match)!=1: raise ValueError('anchor '+match[:80])
    return text.replace(match,body)

def transform(src,mode):
    src=sub(src,'profile_phase runtime.start\n','')
    src=sub(src,'"$php_bin" -n -r \'exit(0);\' || {',
            'profile_php "$php_bin" -n -r \'exit('+('43' if mode=='reject' else '0')+');\' || {')
    src=sub(src,'profile_phase controller.inputs',r'''profile_php() {
  local rc=0
  profile_job begin first_php
  "$@" || rc=$?
  profile_job end first_php
  return "$rc"
}
profile_phase controller.inputs''')
    src=sub(src,'\nphp_darwin_select_ruby\n','\nprofile_job begin ruby_probe\nphp_darwin_select_ruby\nprofile_job end ruby_probe\n')
    if mode=='control': return src
    assert mode in ['overlap','guarded','reject','badlink']
    a=src.index('expected_runtime_version=$metadata_php_semver')
    b=src.index('php_darwin_verify_runtime "$brew_prefix"',a)
    c=src.index('PHP_DARWIN_PHASE=homebrew.dependencies',b)
    assignment=src[a:b]
    runtime=src[b:c].split(' || php_darwin_die')[0]
    src=sub(src,src[a:c],'''runtime_rc=0
wait "$run_check_pid" || runtime_rc=$?
run_check_pid=
if [ "$runtime_rc" -ne 0 ]; then
  cat "$tmp_dir/runtime-check.log" >&2
  php_darwin_die 'cached PHP installation validation failed'
fi
''')
    precheck=''
    if mode!='overlap':
        precheck='''profile_job begin early_links
php_darwin_verify_links "$brew_prefix" "$installed_links_file" || {
  echo "Runtime link precheck failed" >&2
  exit 1
}
profile_job end early_links
'''
        # Supply a bad comparison manifest to the child, without changing
        # any installed links or the original final verification.
        if mode=='badlink':
            precheck=': > "$tmp_dir/empty-test-manifest"\n'+precheck.replace('$installed_links_file','$tmp_dir/empty-test-manifest')
    anchor='if [ -n "$tap_pid" ] && [ ! -f "$tap_path/Formula/$formula.rb" ]; then'
    src=sub(src,anchor,assignment+'(\n'+precheck+runtime+'\n) > "$tmp_dir/runtime-check.log" 2>&1 &\nrun_check_pid=$!\n'+anchor)
    anchor='  php_darwin_reap_job "$missing_pid" 0'
    src=sub(src,anchor,'  if [ -n "${run_check_pid:-}" ]; then wait "$run_check_pid" 2>/dev/null || true; fi\n'+anchor)
    return src

if __name__=='__main__':
    path=Path(sys.argv[1])/'controller.sh'
    path.write_text(transform(path.read_text(),os.environ['TREATMENT']))
