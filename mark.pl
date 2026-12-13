use strict;
use warnings;
use Digest::SHA qw(sha256_hex);

my ($kind,$source,$pins)=@ARGV;
open my $in,'<',$source or die $!;
my $text=do {local $/; <$in>};
my $digest=sha256_hex($text);
open my $pin,'<',$pins or die $!;
die "Unrecognized $kind $digest" unless grep { /^\Q$digest\E\t\Q$kind\E\t/ } <$pin>;

# Add markers to the pinned copies only. Never change command or pipeline status
# capture. A phase runs until the next marker on the same foreground timeline.
sub mark {
  my ($re,$label)=@_;
  my $n=($text =~ s/^($re)/profile_phase $label\n$1/mg);
  die "Expected one $label anchor, got ".($n||0) unless $n==1;
}
if ($kind eq 'bootstrap') {
  mark(qr/version=\$\{1:-/, 'bootstrap.validate');
  mark(qr/archive="\$tmp_dir\/\$asset"/, 'manifest.select');
  mark(qr/    php_darwin_select_prefix /, 'dependency.select');
  mark(qr/  release_url=\$\{PHP_DARWIN_RELEASE_URL/, 'archive.prepare');
  $text =~ s/^php_darwin_start_archive_hash\(\) \{ /$&profile_phase archive.sha256; /m or die 'hash';
  $text =~ s/^php_darwin_wait_for_archive_hash\(\) \{ :; \}/php_darwin_wait_for_archive_hash() { profile_phase archive.validate; }/m or die 'hash completion';
  mark(qr/case "\$\(tar --version\)" in/, 'controller.read');
  mark(qr/bash -n "\$tmp_dir\/install.sh"/, 'controller.syntax');
  mark(qr/exit "\$status"$/m, 'bootstrap.cleanup');
} elsif ($kind eq 'controller') {
  mark(qr/PHP_DARWIN_PHASE=input/, 'controller.inputs');
  mark(qr/for linked_php_path in /, 'homebrew.scan');
  mark(qr/archive=\$local_archive$/m, 'controller.metadata');
  mark(qr/php_darwin_package_inventory /, 'controller.plan');
  mark(qr/PHP_DARWIN_PHASE=homebrew\.prepare\.wait/, 'homebrew.wait');
  mark(qr/case "\$tap_path" in/, 'tap.prepare');
  mark(qr/PHP_DARWIN_PHASE=homebrew\.prepare$/m, 'state.backup');
  mark(qr/php_darwin_php_command_links prepare /, 'links.prepare');
  mark(qr/php_darwin_existing_paths /, 'paths.inventory');
  mark(qr/php_darwin_install_state plan /, 'dependencies.plan');
  mark(qr/  PHP_DARWIN_PHASE=homebrew.unlink$/m, 'dependencies.unlink');
  mark(qr/  php_darwin_existing_paths /, 'paths.refresh');
  mark(qr/if \[ -s "\$preserved_dependency_links_file" \]; then/, 'links.filter');
  mark(qr/PHP_DARWIN_PHASE=archive.extract/, 'extract.paths');
  mark(qr/extract_exclusions=\$\(mktemp/, 'extract.filter');
  mark(qr/permission_records=\$\(mktemp/, 'extract.permissions');
  mark(qr/if \[\[ "\$tar_version" == \*bsdtar\* \]\] && \[ -n "\$frames"/, 'extract.workers');
  mark(qr/restore_permissions \|\| exit 1/, 'extract.restore');
  mark(qr/PHP_DARWIN_PHASE=homebrew.tap$/m, 'tap.install');
  mark(qr/PHP_DARWIN_PHASE=homebrew.receipts$/m, 'receipts');
  mark(qr/  PHP_DARWIN_PHASE=homebrew.trust$/m, 'trust');
  mark(qr/PHP_DARWIN_PHASE=homebrew.configure$/m, 'configuration');
  mark(qr/PHP_DARWIN_PHASE=homebrew.link$/m, 'links.verify');
  mark(qr/PHP_DARWIN_PHASE=runtime.verify$/m, 'runtime.verify');
  mark(qr/"\$php_bin" -n -r 'exit\(0\);'/, 'runtime.start');
  mark(qr/php_darwin_resolve_tap_and_dependencies$/m, 'dependencies.wait');
  mark(qr/PHP_DARWIN_PHASE=homebrew.finalize$/m, 'tap.finalize');
  mark(qr/if \[ -n "\$\{PHP_DARWIN_PREFETCH_DIR:-\}" \]; then/, 'extensions');
  mark(qr/  PHP_DARWIN_PHASE=cleanup$/m, 'controller.cleanup');
} else {die "Unexpected script type"};
print $text;
