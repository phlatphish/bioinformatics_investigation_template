#!/usr/bin/env perl
# check_standalone.pl -- would a clone of this repository be enough by itself?
#
#   perl tools/check_standalone.pl
#
# Lists every claim, run, input and script that a clone could not account for.
# Reads only the repository, even where the large data are reachable, so the
# answer is the same in the working copy and in a clone. Changes nothing.
#
# Output: one tab-separated line per finding on STDOUT (level, rule, item,
# message) and a summary on STDERR. The rules are in
# docs/reference/standalone_rules.md.
# Exit status: 0 no FAIL; 1 at least one FAIL; 2 the check could not run.
#
# Used by start_run.sh and finish_run.sh to test one run before it is recorded:
#   --run DIR          check only this run directory
#   --conda-env NAME   conda environment active at launch, or none
#   --commit SHA       commit to look files up in (default HEAD)
#   --finishing        require tool versions; don't look at the data's sizes
#
# Core modules only; needs git.

use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../scripts/lib";
use Digest::SHA;
use File::Temp qw(tempdir);
use Getopt::Long;
use Paths qw(repo_root load_paths);

my $LIMIT     = 50_000_000;      # bytes; same number as tools/size_limit.sh
my $REPO_WARN = 1_000_000_000;   # bytes
my $LEDGER    = 'docs/state/claims_ledger.tsv';
my $EXTERNAL  = 'docs/reference/external_locations.tsv';
my $ORIGINS   = 'docs/reference/data_provenance.tsv';
my $CHECKSUMS = 'docs/reference/checksums';
my @EXT_COLS  = qw(path location kind bytes sha256 lfs_pointer authoritative notes accession regenerate_by);
my @ORI_COLS  = qw(file step step_type input command tool_version source accession performed_on identity_check notes);
my @PROV      = qw(run_id module created started ended finished host user repo repo_commit
                   code_clean cmd_sha256 conda_env exit_status);
my %KIND      = map { $_ => 1 } qw(primary database run_output);
my %STEP      = map { $_ => 1 } qw(sample library sequencing assembly annotation download other);
# folders that usually hold data on servers and personal machines
my $MACHINE   = qr{/(?:home|data|mnt|media|scratch|work|projects?|opt|srv|nfs|gpfs|lustre|storage|Users|Volumes)};
my $RUN       = qr{m\d{2}_[a-z0-9_]+/\d{8}_[a-z0-9_]+};
my $SHA       = qr{[0-9a-f]{64}};

my ($run_dir, $conda_env, $commit, $finishing) = (undef, 'none', 'HEAD', 0);
GetOptions('run=s' => \$run_dir, 'conda-env=s' => \$conda_env, 'commit=s' => \$commit,
           'finishing' => \$finishing) && !@ARGV or exit 2;

my $root = repo_root();
chdir $root or stop("cannot enter $root: $!");
my ($top, $in_git) = git('rev-parse', '--show-toplevel');
stop("$root is not the top of a git repository") unless $in_git && defined $top && same_dir($top, $root);
stop('the repository has no commit yet') unless (git('rev-parse', '--verify', '-q', 'HEAD'))[-1];
stop('this is a shallow clone, so the commits that runs recorded are missing; run: git fetch --unshallow')
    if (git('rev-parse', '--is-shallow-repository'))[0] eq 'true';

my (@found, %count, %failed_item);
my (%tracked, %sha_cache, %cat_cache, %outputs_cache, %prov_cache, %lists, $here);
my %named;    # runs named by claims, inputs and external rows

# ---- what git tracks ------------------------------------------------------
my @index = git0('ls-files', '-s', '-z');
for (@index) {
    my ($mode, $path) = /^(\d+) \S+ \d+\t(.*)$/s or stop("cannot read git index entry: $_");
    $tracked{$path} = $mode;
}
my $keys = eval { load_paths("$root/config/paths.tsv") } or stop("config/paths.tsv: $@");
my ($ext, $ext_dirs) = read_external();

if (defined $run_dir) { check_one_run_directory() }
else {
    check_repository();
    check_data();
    check_claims();
    check_runs();
    warnings_only();
}

print join("\t", @$_), "\n" for ([qw(level rule item message)]) x !!@found, @found;
printf STDERR "%s: FAIL %d, WARN %d\n", defined $run_dir ? 'run check' : 'standalone check',
    $count{FAIL} // 0, $count{WARN} // 0;
exit($count{FAIL} ? 1 : 0);

# ---- G: repository --------------------------------------------------------
sub check_repository {
    for (git0('-c', 'status.renames=false', 'status', '--porcelain', '-z')) {
        my ($state, $path) = /^(..) (.*)$/s or next;
        fail('G1', $path, $state eq '??' ? 'untracked: a clone will not have it' : 'uncommitted change');
    }
    my %lfs;
    my @attr = git0_stdin([sort keys %tracked], 'check-attr', '-z', '--stdin', 'filter');
    while (my ($path, undef, $value) = splice @attr, 0, 3) { $lfs{$path} = 1 if $value eq 'lfs' }
    for my $p (sort keys %tracked) {
        if ($tracked{$p} eq '160000') { fail('G2', $p, 'submodule: its content is not in this repository'); next }
        if ($tracked{$p} eq '120000') {
            my $to = readlink($p) // '';
            (my $dir = $p) =~ s{[^/]*$}{};
            fail('G2', $p, "link leads outside the repository: $to") if $to =~ m{^/} || !defined inside("$dir$to");
            next;
        }
        next unless -f $p;
        fail('G2', $p, (-s $p) . " bytes, over the $LIMIT limit") if -s $p > $LIMIT;
        fail('G2', $p, 'stored through Git LFS: a clone may hold only a pointer') if $lfs{$p} || lfs_pointer($p);
    }
    for my $l (lines('config/paths.tsv')) {
        next if $l =~ /^\s*(#|$)/ || $l =~ /^key\t/;
        my ($k, $v) = split /\t/, $l, -1;
        fail('G3', "{$k}", "absolute path in config/paths.tsv; put it in config/paths.local.tsv: $v") if $v =~ m{^[/~\$]};
    }
    fail('G3', 'config/paths.local.tsv', 'is tracked; it belongs to one machine') if $tracked{'config/paths.local.tsv'};

    my %roots;
    for my $r (recorded_runs()) {
        my $repo = provenance("runs/$r")->{repo} // next;
        (my $parent = $repo) =~ s{/[^/]+/*$}{};
        $roots{$parent =~ m{^/[^/]+/.} ? $parent : $repo} = 1;
    }
    for my $p (grep { m{^(scripts|workflow)/} || m{^runs/$RUN/cmd\.sh$} } sort keys %tracked) {
        next if $p =~ /\.md$/ || $tracked{$p} !~ /^100/ || !-f $p || -B $p && -s $p;
        machine_paths('G4', $p, $p, sort keys %roots);
    }
}

# ---- C: claims ------------------------------------------------------------
sub check_claims {
    return fail('C5', $LEDGER, 'missing') unless present($LEDGER);
    my ($head, @rows) = map { [split /\t/, $_, -1] } grep { /\S/ } lines($LEDGER);
    for my $f (@rows) {
        next if @$f != @$head;                    # reported by check_claims.pl
        my %r; @r{@$head} = @$f;
        next if $r{status} eq 'retired' || $r{status} =~ /^superseded_by:/ || $r{kind} ne 'value';
        my ($id, $path, $want) = @r{qw(claim_id evidence_path evidence_sha256)};
        my $sha;
        if ($path =~ /^\{/) {
            my $e = $ext->{$path};
            if (!$e) {
                fail('C3', $id, "evidence is outside git with no row in external_locations.tsv: $path"); next;
            }
            fail('C3', $id, "evidence is outside git but only $e->{bytes} bytes; promote it into results/: $path")
                if $e->{bytes} =~ /^\d+$/ && $e->{bytes} <= $LIMIT;
            $sha = $e->{sha256};
            claim_run($id, $1, undef, undef) if $path =~ m{^\{(?:results|work)\}/($RUN)/};
            warning('C3', $id, "evidence is outside git, so a clone cannot check the value: $path");
        } else {
            if (!present($path)) {
                fail('C1', $id, (-e $path ? 'evidence is not tracked by git: ' : 'evidence not found: ') . $path); next;
            }
            $sha = sha($path);
            if    ($path =~ m{^results/($RUN)/(.+)$}s) { claim_run($id, $1, $2, $sha) }
            elsif ($path =~ m{^runs/($RUN)/}s)         { claim_run($id, $1, undef, undef) }
            elsif ($path =~ m{^results/})              { fail('C2', $id, "evidence is in results/ but not in a run's folder: $path") }
            else                                       { warning('C2', $id, "no recorded run behind the evidence: $path") }
        }
        if    ($want eq '')   { fail('C4', $id, 'evidence_sha256 is empty; run check_claims.pl --update') }
        elsif ($want ne $sha) { fail('C4', $id, "evidence_sha256 differs from $path") }
    }

    # the ledger's own check, with every outside path made unreachable
    my $tmp = tempdir(CLEANUP => 1);
    open my $o, '>', "$tmp/paths.tsv" or stop("cannot write in $tmp: $!");
    print $o "key\tpath\n", map { "$_\t$tmp/unreachable/$_\n" } sort keys %$keys;
    close $o or stop("cannot write in $tmp: $!");
    my $out = qx{perl tools/check_claims.pl --paths '$tmp/paths.tsv' --log '$tmp/log' 2>&1};
    my $rc = $? >> 8;
    my $told = 0;
    for my $l (-f "$tmp/log" ? lines("$tmp/log") : ()) {
        if ($l =~ /^# schema error: (.*)/) { fail('C5', $LEDGER, $1); $told++; next }
        my ($id, undef, undef, $res, $why) = split /\t/, $l, 5;
        next unless defined $res && $res eq 'FAIL';
        $told++;
        fail('C5', $id, "check_claims.pl: $why") unless $failed_item{$id};
    }
    fail('C5', $LEDGER, "check_claims.pl stopped: $out") if $rc && !$told;
}

sub claim_run {
    my ($id, $run, $file, $sha) = @_;
    my $out = run_outputs($run, "claim $id") or return fail('C2', $id, "its run has no record: runs/$run");
    my $rc = provenance("runs/$run")->{exit_status} // 'missing';
    fail('C2', $id, "its run did not succeed (exit status $rc): runs/$run") if $rc ne '0';
    return unless defined $file;
    fail('C2', $id, "evidence differs from what the run produced: results/$run/$file")
        if ($out->{$file} // '') ne $sha;
}

# ---- R: runs --------------------------------------------------------------
sub check_runs {
    my %history = map { $_ => 1 } split /\n/, (git('rev-list', 'HEAD'))[0];
    my %have = map { $_ => 1 } recorded_runs();
    my %done;
    for my $r (sort keys %have) {
        my $dir = "runs/$r";
        my $p = provenance($dir);
        check_record($dir, $r, $p->{conda_env} // '', 1);

        my ($module, $run_id) = split m{/}, $r;
        for my $f (@PROV) { fail('R2', $dir, "provenance.tsv: $f is missing, empty or repeated") if ($p->{$f} // '') eq '' }
        fail('R2', $dir, 'provenance.tsv names another run')
            if ($p->{run_id} // $run_id) ne $run_id || ($p->{module} // $module) ne $module;
        fail('R2', $dir, 'code_clean is not yes') if ($p->{code_clean} // 'yes') ne 'yes';

        my $c = $p->{repo_commit} // '';
        if ($history{$c}) {
            check_scripts($dir, "$dir/cmd.sh", $c);
            check_inputs($dir, "$dir/inputs.tsv", $c);
        } elsif ($c ne '') {
            fail('R3', $dir, "repo_commit is not in this history (squashed or rebased?): $c");
        }

        my $out = run_outputs($r) or next;
        for my $f (map { s{^\Q$dir/\E}{}r } grep { m{^\Q$dir/\E} } sort keys %tracked) {
            next if $f eq 'outputs.sha256' || !-f "$dir/$f";
            fail('R4', "$dir/$f", !$out->{$f} ? 'not listed in outputs.sha256' : 'differs from outputs.sha256')
                if ($out->{$f} // '') ne sha("$dir/$f");
        }
    }
    for my $r (sort keys %named) {
        fail('R1', "runs/$r", "no record of this run, named by $named{$r}") unless $have{$r};
    }
    for my $p (grep { m{^results/} && !m{(^|/)\.gitkeep$} && $_ ne 'results/readme.md' } sort keys %tracked) {
        my ($r, $f) = $p =~ m{^results/($RUN)/(.+)$}s
            or do { fail('R7', $p, "not in a run's folder"); next };
        my $out = run_outputs($r, $p) or do { fail('R7', $p, "its run has no record: runs/$r"); next };
        next unless -f $p;
        fail('R7', $p, 'not an output of this run, or changed since') if ($out->{$f} // '') ne sha($p);
    }
}

# files that make up a record, and the environments cmd.sh uses
sub check_record {
    my ($dir, $r, $env, $versions) = @_;
    my $there = sub { my $f = "$dir/$_[0]"; defined $run_dir ? -f $f : present($f) };
    for my $f (qw(cmd.sh inputs.tsv provenance.tsv), defined $run_dir ? () : 'outputs.sha256') {
        fail('R1', $dir, "$f is missing") unless $there->($f);
    }
    if (!defined $run_dir && !$there->('run.log')) {
        my $e = $ext->{"{results}/$r/run.log"};
        my $out = run_outputs($r) || {};
        fail('R1', $dir, 'run.log is missing and not registered as an outside file')
            unless $e && $e->{sha256} eq ($out->{'run.log'} // '');
    }
    if ($env ne 'none') {
        fail('R1', $dir, 'env.yml is missing') unless $there->('env.yml');
    } elsif ($versions) {
        my @v = $there->('tool_versions.tsv') ? grep { /^[^\t]+\t[^\t]+$/ } lines("$dir/tool_versions.tsv") : ();
        fail('R1', $dir, 'no conda environment, so tool_versions.tsv needs at least one tool and version') unless @v > 1;
    }
    return unless -f "$dir/cmd.sh";
    my %seen;
    for my $l (code_lines("$dir/cmd.sh")) {
        my @names = $l->[1] =~ /\b(?:activate)\s+["']?([^\s"';&|)]+)/g;
        push @names, $1 if $l->[1] =~ /\b(?:conda|mamba|micromamba)\s+run\b.*?\s(?:-n|--name)[ =]["']?([^\s"';&|)]+)/;
        for my $n (@names) {
            next if $n eq $env || $seen{$n}++;
            if ($n =~ /[\$\/]/) { warning('R1', $dir, "cmd.sh line $l->[0] uses an environment that cannot be named from the text: $n"); next }
            fail('R1', $dir, "cmd.sh uses environment $n, but env_$n.yml is missing (start_run.sh --env $n)")
                unless $there->("env_$n.yml");
        }
    }
}

# $REPO/... files named in cmd.sh
sub check_scripts {
    my ($item, $file, $c) = @_;
    return unless -f $file;
    my %seen;
    for my $l (code_lines($file)) {
        while ($l->[1] =~ m{\$(?:REPO\b|\{REPO\})["']?/([\w./+@%-]*)([\$\{*?\[]?)}g) {
            my ($p, $more) = ($1, $2);
            $p =~ s{[^/]*$}{} if $more ne '';     # a variable or pattern follows: check the folder
            $p =~ s{[./]+$}{};
            next if $p eq '' || $seen{$p}++;
            my $q = inside($p);
            if (!defined $q) { fail('R5', $item, "cmd.sh line $l->[0] leaves the repository; use path_for: \$REPO/$p"); next }
            fail('R5', $item, "cmd.sh line $l->[0] uses \$REPO/$q, which is not in commit " . short($c)) unless in_commit($c, $q);
        }
    }
}

sub check_inputs {
    my ($item, $file, $c) = @_;
    return unless -f $file;                       # R1 reports it
    my ($head, @rows) = map { [split /\t/, $_, -1] } grep { /\S/ && !/^#/ } lines($file);
    return fail('R6', $item, "inputs.tsv: header must be path, role") unless $head && join("\t", @$head) eq "path\trole";
    return fail('R6', $item, "inputs.tsv is empty; list the inputs, or write the single path 'none'") unless @rows;
    my $none = grep { $_->[0] eq 'none' } @rows;
    return if $none && @rows == 1;
    return fail('R6', $item, "inputs.tsv: 'none' must be the only row") if $none;
    for my $row (@rows) {
        my $why = input_problem($item, $row->[0], $c);
        fail('R6', $item, "input $row->[0]: $why") if defined $why;
    }
}

# undef if the input can be accounted for; otherwise the reason it can't
sub input_problem {
    my ($item, $path, $c) = @_;
    return 'empty path' if $path eq '';
    if ($path !~ /^\{/) {
        return 'absolute path; use {key}/... from config/paths.tsv' if $path =~ m{^[/~\$]};
        my $q = inside($path);
        return 'leaves the repository; use {key}/...' unless defined $q;
        return in_commit($c, $q) ? undef : 'not in the repository at commit ' . short($c);
    }
    my ($key, $rest) = $path =~ m!^\{([^}]+)\}/(.+)$!s or return 'must look like {key}/path';
    return "unknown key {$key}" unless exists $keys->{$key};
    return 'path must not contain ..' if "/$rest/" =~ m{/\.\.?/};
    my $local = defined $run_dir && !$finishing ? here($key, $rest) : undef;
    return "not found on this machine: $local" if defined $local && !-e $local;

    if (($key eq 'work' || $key eq 'results') && $rest =~ m{^($RUN)/(.*)$}s) {
        my ($r, $f) = ($1, $2);
        my $out = run_outputs($r, $item) or return "its run has no record: runs/$r";
        return 'not an output of that run'
            unless $f eq '' || ($f =~ m{/$} ? grep { index($_, $f) == 0 } keys %$out : $out->{$f});
        my $rc = provenance("runs/$r")->{exit_status} // 'missing';
        warning('R6', $item, "input $path comes from a run that did not succeed (exit status $rc)") if $rc ne '0';
        return undef;
    }
    if (my $e = $ext->{$path}) {
        return "size here (" . (-s $local) . ") differs from external_locations.tsv ($e->{bytes})"
            if defined $local && $path !~ m{/$} && (-s $local) != $e->{bytes};
        return undef;
    }
    for my $d (@$ext_dirs) {
        next unless index($path, $d) == 0;
        my $list = checksum_list($ext->{$d}{sha256}) or return "$d has no checksum list in $CHECKSUMS/";
        my $f = substr $path, length $d;
        return 'not in the checksum list of ' . $d
            unless $f =~ m{/$} ? grep { index($_, $f) == 0 } keys %$list : $list->{$f};
        return undef;
    }
    return 'no row in external_locations.tsv (tools/register_external.pl adds one)';
}

# ---- D: data outside git --------------------------------------------------
sub read_external {
    my (%e, @dirs);
    return (\%e, \@dirs) unless -f $EXTERNAL;
    my $n = 0;
    for my $l (lines($EXTERNAL)) {
        $n++;
        if ($n == 1) { stop("$EXTERNAL header must be: @EXT_COLS") if $l ne join("\t", @EXT_COLS); next }
        next if $l =~ /^\s*(#|$)/;
        my @f = split /\t/, $l, -1;
        stop("$EXTERNAL line $n: expected " . @EXT_COLS . ' columns, got ' . @f) if @f != @EXT_COLS;
        my %r; @r{@EXT_COLS} = @f;
        if ($e{$r{path}}) { $e{$r{path}}{twice} = 1; next }
        $e{$r{path}} = \%r;
        push @dirs, $r{path} if $r{path} =~ m{/$};
    }
    return (\%e, [sort { length $b <=> length $a } @dirs]);
}

sub check_data {
    fail('D1', $EXTERNAL, 'missing') unless present($EXTERNAL);
    my %steps;
    if (!present($ORIGINS)) { fail('D4', $ORIGINS, 'missing') }
    else {
        my ($head, @rows) = map { [split /\t/, $_, -1] } grep { /\S/ && !/^#/ } lines($ORIGINS);
        if (!$head || join("\t", @$head) ne join("\t", @ORI_COLS)) { fail('D4', $ORIGINS, "header must be: @ORI_COLS") }
        else {
            for my $f (@rows) {
                if (@$f != @ORI_COLS) { fail('D4', $ORIGINS, 'expected ' . @ORI_COLS . ' columns, got ' . @$f . ": $f->[0]"); next }
                my %r; @r{@ORI_COLS} = @$f;
                push @{ $steps{$r{file}} }, \%r;
            }
        }
    }
    for my $file (sort keys %steps) {
        fail('D4', $file, 'has origin steps, but is neither in external_locations.tsv nor in git') unless $ext->{$file} || present($file);
        my ($n, $unknown) = (0, 0);
        for my $s (@{ $steps{$file} }) {
            $n++;
            fail('D4', $file, "step '$s->{step}' where $n was expected; steps count up from 1") if $s->{step} ne $n;
            fail('D4', $file, "step $n: unknown step_type '$s->{step_type}'") unless $STEP{$s->{step_type}};
            my @empty = grep { $_ ne 'notes' && $s->{$_} =~ /^\s*$/ } @ORI_COLS;
            fail('D4', $file, "step $n: empty @empty; write unknown or not_applicable") if @empty;
            $unknown += grep { $s->{$_} eq 'unknown' } @ORI_COLS;
        }
        warning('D4', $file, "$unknown origin value(s) recorded as unknown") if $unknown;
    }
    for my $path (sort keys %$ext) {
        my $e = $ext->{$path};
        my ($key) = $path =~ m!^\{([^}]+)\}/.!;
        fail('D1', $path, 'listed more than once') if $e->{twice};
        fail('D1', $path, 'path must be {key}/... with a key from config/paths.tsv') unless defined $key && exists $keys->{$key};
        fail('D1', $path, "unknown kind '$e->{kind}'") unless $KIND{$e->{kind}};
        fail('D1', $path, 'location is empty') if $e->{location} eq '';
        fail('D1', $path, 'bytes must be a whole number') unless $e->{bytes} =~ /^\d+$/;
        fail('D1', $path, 'sha256 must be 64 hex characters') unless $e->{sha256} =~ /^$SHA$/;
        my $list = $path =~ m{/$} ? checksum_list($e->{sha256}) : undef;
        fail('D1', $path, "no tracked list in $CHECKSUMS/ has this row's checksum") if $path =~ m{/$} && !$list;
        fail('D2', $path, 'needs an accession or regenerate_by') if $e->{accession} eq '' && $e->{regenerate_by} eq '';
        warning('D2', $path, 'not deposited, so this is the only copy on record') if $e->{accession} eq 'not_deposited';
        if ($e->{kind} eq 'run_output') { run_output_row($path, $e, $list) }
        fail('D4', $path, 'primary data with no steps in data_provenance.tsv') if $e->{kind} eq 'primary' && !$steps{$path};
    }
}

sub run_output_row {
    my ($path, $e, $list) = @_;
    my ($r) = $e->{regenerate_by} =~ m{^runs/($RUN)/?$}
        or return fail('D3', $path, 'a run_output needs regenerate_by = runs/<module>/<run_id>');
    my $out = run_outputs($r, $path) or return fail('D3', $path, "its run has no record: runs/$r");
    my ($f) = $path =~ m{^\{(?:results|work)\}/\Q$r\E/(.*)$}s
        or return fail('D3', $path, "path is not in the folder of runs/$r");
    my %want = $list ? (map { ("$f$_" => $list->{$_}) } keys %$list) : ($f => $e->{sha256});
    my @bad = grep { ($out->{$_} // '') ne $want{$_} } sort keys %want;
    fail('D3', $path, "differs from what runs/$r produced: $bad[0]") if @bad;
}

# ---- warnings that have no rule of their own ------------------------------
sub warnings_only {
    my $tag = 'TODO(' . 'customize)';
    for my $p (sort keys %tracked) {
        next if $p =~ m{^(runs|results)/} || $tracked{$p} !~ /^100/ || !-f $p || -s $p > 1_000_000;
        my $n = grep { index($_, $tag) >= 0 } lines($p);
        warning('-', $p, "$n fill-in(s) still marked $tag") if $n;
    }
    my ($ahead, $ok) = git('rev-list', '--count', '@{upstream}..HEAD');
    if    (!$ok)   { warning('-', 'HEAD', 'this branch has no upstream, so nothing shows that it was pushed') }
    elsif ($ahead) { warning('-', 'HEAD', "$ahead commit(s) not pushed") }
    my %size = (git('count-objects', '-v'))[0] =~ /^(size|size-pack): (\d+)$/mg;
    my $total = 1024 * (($size{size} // 0) + ($size{'size-pack'} // 0));
    warning('-', 'repository', "git history is $total bytes, over $REPO_WARN") if $total > $REPO_WARN;
}

# ---- one run, before it is launched or recorded ---------------------------
sub check_one_run_directory {
    my ($full, $ok) = git('rev-parse', '--verify', '-q', "$commit^{commit}");
    stop("no such commit: $commit") unless $ok;
    check_record($run_dir, '', $conda_env, $finishing);
    check_scripts($run_dir, "$run_dir/cmd.sh", $full);
    check_inputs($run_dir, "$run_dir/inputs.tsv", $full);
    (my $inv = $root) =~ s{/[^/]+$}{};
    machine_paths('G4', "$run_dir/cmd.sh", "$run_dir/cmd.sh", $inv =~ m{^/[^/]+/.} ? $inv : $root);
}

# ---- helpers --------------------------------------------------------------
sub fail    { my ($rule, $item, $msg) = @_; add('FAIL', $rule, $item, $msg); $failed_item{$item} = 1; return }
sub warning { my ($rule, $item, $msg) = @_; add('WARN', $rule, $item, $msg); return }
sub add     { my @f = @_; s/[\t\r\n]+/ /g for @f; push @found, \@f; $count{$f[0]}++; return }
sub stop    { print STDERR "check_standalone.pl: $_[0]\n"; exit 2 }
sub short   { return substr $_[0], 0, 10 }
sub present { my ($p) = @_; return $tracked{$p} && -f $p }

sub same_dir { my @a = stat $_[0]; my @b = stat $_[1]; return @a && @b && $a[0] == $b[0] && $a[1] == $b[1] }

sub git_raw {
    my ($stdin, @args) = @_;
    my $tmp;
    if ($stdin) { $tmp = File::Temp->new; print $tmp map { "$_\0" } @$stdin; close $tmp }
    my $pid = open(my $fh, '-|') // stop("cannot start git: $!");
    if (!$pid) {
        open STDERR, '>', '/dev/null';
        if ($tmp) { open STDIN, '<', $tmp->filename or exit 127 }
        exec('git', @args) or exit 127;
    }
    local $/;
    my $out = <$fh> // '';
    close $fh;
    return ($out, $? == 0);
}
sub git        { my ($out, $ok) = git_raw(undef, @_); chomp $out; return ($out, $ok) }
sub git0       { my ($out, $ok) = git_raw(undef, @_); stop("git @_ failed") unless $ok; return split /\0/, $out }
sub git0_stdin { my ($in, @a) = @_; my ($out, $ok) = git_raw($in, @a); stop("git @a failed") unless $ok; return split /\0/, $out }

sub in_commit {
    my ($c, $p) = @_;
    $p =~ s{/+$}{};
    return $cat_cache{$c}{$p} //= (git('cat-file', '-e', $p eq '' ? $c : "$c:$p"))[1] ? 1 : 0;
}

# fold . and ..; undef if the path climbs out of the repository
sub inside {
    my ($p) = @_;
    my @out;
    for my $part (split m{/+}, $p) {
        next if $part eq '' || $part eq '.';
        if ($part eq '..') { return undef unless @out; pop @out; next }
        push @out, $part;
    }
    return join '/', @out;
}

# where {key}/rest is on this machine, with local overrides; only for --run
sub here { my ($key, $rest) = @_; $here ||= load_paths(); return exists $here->{$key} ? "$here->{$key}/$rest" : undef }

sub lines {
    my ($p) = @_;
    open my $fh, '<', $p or stop("cannot read $p: $!");
    my @l = <$fh>;
    close $fh;
    s/\r?\n\z// for @l;
    return @l;
}

# [line number, text] for lines that are not comments
sub code_lines {
    my $n = 0;
    return grep { $_->[1] !~ /^\s*#/ } map { [++$n, $_] } lines($_[0]);
}

sub machine_paths {
    my ($rule, $item, $file, @roots) = @_;
    my $own = @roots ? join('|', map { quotemeta } @roots) : '(?!)';
    for my $l (code_lines($file)) {
        next if $l->[1] =~ /abs-path-ok:\s*\S/;
        next unless $l->[1] =~ m{(?:^|[\s=(,:<>\[])["'`]?($MACHINE(?:/[\w.\$\{][^\s"'`;,)]*|(?=["'`\s;,)]|$)))}
                 || $l->[1] =~ m{((?:$own)(?![\w.-])[^\s"'`;,)]*)};
        fail($rule, $item, "line $l->[0] has a path that exists on one machine: $1");
    }
}

sub sha { my ($p) = @_; return $sha_cache{$p} //= Digest::SHA->new(256)->addfile($p, 'b')->hexdigest }

sub lfs_pointer {
    my ($p) = @_;
    return 0 if -s $p > 1024;
    open my $fh, '<:raw', $p or return 0;
    my $l = <$fh> // '';
    return $l =~ m{^version https://git-lfs};
}

sub read_sums {
    my %s;
    for (lines($_[0])) { $s{$2} = $1 if /^($SHA) [ *](.+)$/s }
    return \%s;
}

sub recorded_runs {
    my %r;
    for (keys %tracked) { $r{$1} = 1 if m{^runs/($RUN)/} }
    return sort keys %r;
}

# file => checksum for a recorded run; undef if it has no record.
# With --run the record may not be committed yet, so being on disk is enough.
sub run_outputs {
    my ($r, $by) = @_;
    $named{$r} //= $by if defined $by;
    my $f = "runs/$r/outputs.sha256";
    return undef unless defined $run_dir ? -f $f : present($f);
    return $outputs_cache{$r} //= read_sums($f);
}

# field => value; a repeated field is left out, so it reads as missing
sub provenance {
    my ($dir) = @_;
    return $prov_cache{$dir} if $prov_cache{$dir};
    my (%p, %n);
    if (-f "$dir/provenance.tsv") {
        for (lines("$dir/provenance.tsv")) {
            my ($k, $v) = split /\t/, $_, 2;
            next unless defined $v;
            $p{$k} = $v; $n{$k}++;
        }
    }
    delete $p{$_} for grep { $n{$_} > 1 } keys %n;
    return $prov_cache{$dir} = \%p;
}

sub checksum_list {
    my ($want) = @_;
    if (!%lists) {
        $lists{''} = undef;
        for my $p (sort keys %tracked) {
            $lists{sha($p)} = $p if $p =~ m{^\Q$CHECKSUMS\E/.*\.sha256$} && -f $p;
        }
        if (defined $run_dir) { $lists{sha($_)} = $_ for grep { -f } glob("$CHECKSUMS/*.sha256") }
    }
    return $lists{$want} ? read_sums($lists{$want}) : undef;
}
