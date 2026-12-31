package Paths;
# Paths.pm -- look up data locations so scripts never hard-code absolute paths.
#
#   use FindBin; use lib "$FindBin::Bin/../lib";   # from scripts/<module>/
#   use Paths qw(path_for);
#   my $out = path_for('work', 'm01_qc', $run_id);  # .../work/m01_qc/<run_id>
#
# Keys come from $ENV{INVESTIGATION_PATHS} if set; otherwise from
# config/paths.tsv, with config/paths.local.tsv (untracked, this machine only)
# overriding it key by key. Relative paths start at the repository root, found
# from this file's own location. Unknown and duplicated keys are fatal.
# Core modules only.

use strict;
use warnings;
use Exporter 'import';
use Cwd qw(abs_path);
use File::Basename qw(dirname);
use File::Spec;
our @EXPORT_OK = qw(path_for paths_files load_paths repo_root);

my $ROOT = abs_path(File::Spec->catdir(dirname(File::Spec->rel2abs(__FILE__)), File::Spec->updir, File::Spec->updir));
my $P;

sub repo_root { return $ROOT }

sub paths_files {
    return ($ENV{INVESTIGATION_PATHS}) if $ENV{INVESTIGATION_PATHS};
    return grep { -f $_ } map { "$ROOT/config/$_" } qw(paths.tsv paths.local.tsv);
}

# load_paths(files...): hash reference of key => absolute path; later files win
sub load_paths {
    my @files = @_ ? @_ : paths_files();
    die "config/paths.tsv not found in $ROOT\n" unless @files;
    my %p;
    for my $f (@files) {
        my %seen;
        open my $fh, '<', $f or die "Cannot read $f: $!\n";
        while (my $l = <$fh>) {
            $l =~ s/\r?\n\z//;
            next if $l =~ /^\s*(#|$)/ || $l =~ /^key\t/;
            my ($k, $v) = split /\t/, $l, -1;
            die "$f line $.: need a key and a path\n" unless defined $v && $k ne '' && $v ne '';
            die "$f: duplicated key '$k'\n" if $seen{$k}++;
            $p{$k} = _absolute($v);
        }
        close $fh;
    }
    return \%p;
}

# Resolve against the repository root and fold '.' and '..' without needing
# the path to exist.
sub _absolute {
    my ($v) = @_;
    $v = "$ROOT/$v" unless $v =~ m{^/};
    my @out;
    for my $part (split m{/+}, $v) {
        next if $part eq '' || $part eq '.';
        if ($part eq '..') { pop @out; next }
        push @out, $part;
    }
    return '/' . join('/', @out);
}

sub path_for {
    my ($key, @rest) = @_;
    $P ||= load_paths();
    die "Unknown path key '$key' in " . join(', ', paths_files()) . "\n" unless exists $P->{$key};
    return File::Spec->catfile($P->{$key}, @rest);
}

1;
