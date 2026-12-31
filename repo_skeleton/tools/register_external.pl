#!/usr/bin/env perl
# register_external.pl -- add a file kept outside git to external_locations.tsv
#
#   perl tools/register_external.pl '{raw}/reads.fastq.gz' --kind primary --accession SRR0000000
#   perl tools/register_external.pl '{shared_databases}/pfam/38.0/' --kind database \
#        --regenerate-by 'command that downloads it'
#
# Computes size and SHA-256, so they are never typed by hand. A path ending in
# / registers a whole folder: its file checksums are written to a list in
# docs/reference/checksums/, and the row holds the list's own checksum.
#
#   --kind            primary, database or run_output (required)
#   --accession       public accession, or not_deposited
#   --regenerate-by   runs/<module>/<run_id>, or a command
#                     (one of these two is required)
#   --location        host or URL (default: this host)
#   --notes           free text
#   --if-missing      do nothing if the path is registered with the same
#                     checksum; stop if it differs
#
# After registering primary data, add its origin, step by step, to
# docs/reference/data_provenance.tsv. Commits nothing. Core modules only.

use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../scripts/lib";
use Digest::SHA;
use File::Find;
use Getopt::Long;
use Sys::Hostname;
use Paths qw(load_paths repo_root);

my %o = (accession => '', 'regenerate-by' => '', notes => '', location => (split /\./, hostname())[0]);
GetOptions(\%o, 'kind=s', 'accession=s', 'regenerate-by=s', 'location=s', 'notes=s', 'if-missing') && @ARGV == 1
    or usage();
my $path = $ARGV[0];
usage('--kind must be primary, database or run_output') unless ($o{kind} // '') =~ /^(primary|database|run_output)$/;
usage('give --accession or --regenerate-by') if $o{accession} eq '' && $o{'regenerate-by'} eq '';
usage('a run_output needs --regenerate-by runs/<module>/<run_id>')
    if $o{kind} eq 'run_output' && $o{'regenerate-by'} !~ m{^runs/[^/]+/[^/]+$};
/[\t\r\n]/ and usage('values must not contain tabs or newlines') for $path, @o{qw(accession regenerate-by location notes)};
my ($key, $rest) = $path =~ m!^\{([^}]+)\}/(.+)$! or usage('path must look like {key}/path');
usage('path must be plain, without . or .. parts') if "/$rest" =~ m{/\.\.?(/|$)|//};

my $root = repo_root();
my $table = "$root/docs/reference/external_locations.tsv";
my @cols = qw(path location kind bytes sha256 lfs_pointer authoritative notes accession regenerate_by);
my $keys = load_paths();
die "unknown path key {$key}\n" unless exists $keys->{$key};
my $real = "$keys->{$key}/$rest";
die "folder paths must end in /: $path\n" if -d $real && $path !~ m{/$};
die "not found: $real\n" unless $path =~ m{/$} ? -d $real : -f $real;

open my $in, '<', $table or die "Cannot read $table: $!\n";
my @lines = <$in>;
close $in;
chomp @lines;
die "$table header must be: @cols\n" unless @lines && $lines[0] eq join("\t", @cols);
my ($old) = grep { (split /\t/, $_, -1)[0] eq $path } @lines[1 .. $#lines];
die "already registered: $path\n" if $old && !$o{'if-missing'};

my ($bytes, $sha, $list, $text) = (-s $real, undef, undef, '');
if ($path =~ m{/$}) {
    my @files;
    $bytes = 0;
    find({ no_chdir => 1, wanted => sub { push @files, $_ if -f $_ } }, $real);
    die "folder has no files: $real\n" unless @files;
    for my $f (sort @files) {
        (my $r = $f) =~ s{^\Q$real\E/*}{};
        die "file name contains a newline: $f\n" if $r =~ /\n/;
        $bytes += -s $f;
        $text .= Digest::SHA->new(256)->addfile($f, 'b')->hexdigest . "  $r\n";
    }
    $sha = Digest::SHA::sha256_hex($text);
    (my $slug = lc "${key}_$rest") =~ s/[^a-z0-9.]+/_/g;
    $slug =~ s/_$//;
    $list = "$root/docs/reference/checksums/$slug.sha256";
} else {
    $sha = Digest::SHA->new(256)->addfile($real, 'b')->hexdigest;
}
if ($old) {
    die "already registered with a different checksum: $path\n" if (split /\t/, $old, -1)[4] ne $sha;
    print "already registered: $path\n";
    exit 0;
}
if ($list) {
    die "checksum list exists: $list\n" if -e $list;
    write_file($list, $text);
}
my %r = (path => $path, location => $o{location}, kind => $o{kind}, bytes => $bytes, sha256 => $sha,
         lfs_pointer => 'no', authoritative => 'yes', notes => $o{notes},
         accession => $o{accession}, regenerate_by => $o{'regenerate-by'});
write_file($table, join('', map { "$_\n" } @lines, join("\t", @r{@cols})));
print "registered: $path ($bytes bytes)\n";
print "checksum list: $list\n" if $list;
print "next: add its origin to docs/reference/data_provenance.tsv\n" if $o{kind} eq 'primary';

sub write_file {
    my ($f, $t) = @_;
    my $tmp = "$f.tmp.$$";
    open my $out, '>', $tmp or die "Cannot write $tmp: $!\n";
    print $out $t;
    close $out or die "Cannot write $tmp: $!\n";
    rename $tmp, $f or die "Cannot rename $tmp to $f: $!\n";
}

sub usage {
    print STDERR "$_[0]\n" if @_;
    open my $me, '<', $0 or exit 2;
    while (<$me>) { next if $. == 1; last unless /^#/; print STDERR $_ }
    exit 2;
}
