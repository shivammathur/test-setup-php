use strict;
use warnings;
my ($src,$tmp)=@ARGV;
open my $in,'<',$src or die $!;
my $body=do {local $/; <$in>};
my $old=q{tail -c "+$((offset + 1))" "$archive" | head -c "$bytes" |};
my $new=q{/usr/bin/perl -e 'seek STDIN, shift, 0 or die $!; exec "/usr/bin/head", "-c", shift or die $!' "$offset" "$bytes" < "$archive" |};
my $check=q{[ "${statuses[1]}" -eq 0 ] && [ "${statuses[2]}" -eq 0 ]};
my $both=q{[ "${statuses[0]}" -eq 0 ] && [ "${statuses[1]}" -eq 0 ]};
my $parallel=q{if [[ "$tar_version" == *bsdtar* ]] && [ -n "$frames" ]; then};
my $call=q{php_darwin_extract "$archive" "$brew_prefix" "$exclude_file"};
my $capture=<<'BASH';
ln "$archive" "$RUNNER_TEMP/input.tar.zst" || exit 1
cp "$exclude_file" "$RUNNER_TEMP/excludes" || exit 1
cp "$managed_paths_file" "$RUNNER_TEMP/paths" || exit 1
cp "$package_kegs_file" "$RUNNER_TEMP/kegs" || exit 1
printf '%s' "$frame_plan" > "$RUNNER_TEMP/plan" || exit 1
BASH
open my $curl,'<',"$ENV{GITHUB_WORKSPACE}/candidate.sh" or die $!;
my $actual=do {local $/; <$curl>};
for my $mode (qw(serial current seek curl)) {
  my $candidate=$body;
  if ($mode eq 'curl') {
    $candidate =~ s{php_darwin_extract\(\) \(.*?\n\)\n(?=\n# Source: scripts/installer/install-state.sh)}{$actual}s or die 'curl';
  } elsif ($mode eq 'serial') {
    $candidate =~ s/\Q$parallel\E/if false; then/ or die 'serial';
  } elsif ($mode eq 'seek') {
    $candidate =~ s/\Q$old\E/$new/ or die 'reader';
    $candidate =~ s/\Q$check\E/$both/ or die 'status';
  }
  my ($extract)=$candidate =~ /(php_darwin_extract\(\) \(.*?\n\)\n)\n# Source: scripts\/installer\/install-state.sh/s;
  die 'extractor missing' unless $extract;
  open my $tool, '>', "$tmp/extract-$mode.sh" or die $!;
  print $tool $extract, qq{php_darwin_extract "\$\@"\n};
  close $tool or die $!;
  $candidate =~ s/\Q$call\E/$capture$call/ or die 'capture';
  open my $file, '>', "$tmp/controller-$mode.sh" or die $!;
  print $file $candidate;
  close $file or die $!;
}
