"""Insert a pinned, trusted Ruby selector in a disposable bootstrap.
No code or data from the PHP payload is used until authentication succeeds.
"""
from pathlib import Path
import sys,os
root,kind=Path(sys.argv[1]),sys.argv[2]
file=root/(kind+'.sh')
src=file.read_text()
early=os.environ['TREATMENT']=='preflight'
def insert(old,new):
    global src
    assert src.count(old)==1,old
    src=src.replace(old,new)
if kind=='bootstrap':
    if early:
        code=Path(__file__).with_name('selector.sh').read_text()
        insert('profile_phase manifest.select',code+r'''
profile_phase ruby.spawn
(
  profile_job begin ruby_probe
  php_darwin_configure_homebrew_environment
  php_darwin_select_ruby
  printf '%s\n' "$PHP_DARWIN_RUBY" > "$tmp_dir/probe"
  profile_job end ruby_probe
) &
probe_pid=$!
profile_phase manifest.select''')
        insert('profile_phase controller.read',r'''profile_phase ruby.join
export TEST_PROBED_RUBY=
if wait "$probe_pid" && [ -f "$tmp_dir/probe" ]; then
  IFS= read -r TEST_PROBED_RUBY < "$tmp_dir/probe" || TEST_PROBED_RUBY=
fi
profile_phase controller.read''')
elif kind=='controller':
    # Treat a missing or stale handoff as a cache miss. Never execute a path
    # supplied by the environment. Derive it independently from brew.
    selector=r'''profile_job begin ruby_probe
php_darwin_select_ruby
profile_job end ruby_probe'''
    if early:
        selector=r'''repository=$(brew --repository 2>/dev/null) || repository=
candidate="$repository/Library/Homebrew/vendor/portable-ruby/current/bin/ruby"
if [[ "$repository" = /* && -x "$candidate" && "$candidate" == "${TEST_PROBED_RUBY:-}" ]]; then
  export PHP_DARWIN_RUBY="$candidate"
  profile_job begin reused
  profile_job end reused
else
  php_darwin_select_ruby
fi'''
    insert('\nphp_darwin_select_ruby\n','\nprofile_job begin ruby_selection\n'+selector+'\nprofile_job end ruby_selection\n')
else: raise ValueError(kind)
file.write_text(src)
