#!/usr/bin/env bash
# test_standalone.sh -- is a clone of a new project enough by itself?
#   bash tests/test_standalone.sh        (from the template directory)
#
# Makes a small invented project with two finished runs and one claim, clones
# it to another path without its data, and checks that:
#   1. the standalone check passes in the clone;
#   2. it fails, naming the claim, when the evidence file is removed;
#   3. each rule fails when it is broken, one at a time.
# Works in a temporary folder and leaves nothing behind.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
tmp=$(cd "$(mktemp -d)" && pwd -P); trap 'chmod -R u+w "$tmp"; rm -rf "$tmp"' EXIT
pass=0; fail=0
ok()  { echo "ok   $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
check() { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.org GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.org
unset CONDA_DEFAULT_ENV INVESTIGATION_PATHS

# ---- an invented project --------------------------------------------------
"$here/new_investigation.sh" --root "$tmp" demo >/dev/null
inv="$tmp/demo"; cd "$inv/repo"
tools/new_module.sh m01_qc >/dev/null
printf 'S01\t1200\nS02\t800\n' > ../data/raw/reads.tsv
mkdir ../data/external/set; echo one > ../data/external/set/one.txt; echo two > ../data/external/set/two.txt
tools/register_external.pl '{raw}/reads.tsv' --kind primary --accession not_deposited >/dev/null
tools/register_external.pl '{external}/set/' --kind database --regenerate-by 'download command' >/dev/null
printf '{raw}/reads.tsv\t1\tsample\tnot_applicable\tnot_applicable\tnot_applicable\tinvented\tunknown\tunknown\tnot_applicable\t\n' >> docs/reference/data_provenance.tsv
cat > scripts/m01_qc/count.pl <<'PL'
use strict; use warnings;
print "sample\treads\tstatus\n";
while (<>) { chomp; my @f = split /\t/; print join("\t", @f, $f[1] < 1000 ? 'fail' : 'pass'), "\n" }
PL
git add -A; git commit -qm "open m01"

run=$(tools/new_run.sh m01_qc counts 20261101)
printf '{raw}/reads.tsv\treads\n{external}/set/one.txt\treference\n' >> "$run/inputs.tsv"
printf 'perl\t5\n' >> "$run/tool_versions.tsv"
cat >> "$run/cmd.sh" <<'CMD'
perl "$REPO/scripts/m01_qc/count.pl" "$(path_for raw)/reads.tsv" > counts.tsv
truncate -s 50000001 big.bin
CMD
tools/start_run.sh "$run" >/dev/null 2>&1
tools/finish_run.sh "$run" counts.tsv --external big.bin >/dev/null
run2=$(tools/new_run.sh m01_qc second 20261102)
printf '{work}/m01_qc/20261101_counts/counts.tsv\tcounts\n' >> "$run2/inputs.tsv"
printf 'perl\t5\n' >> "$run2/tool_versions.tsv"
echo 'cp "$(path_for work)/m01_qc/20261101_counts/counts.tsv" copy.tsv' >> "$run2/cmd.sh"
tools/start_run.sh "$run2" >/dev/null 2>&1
tools/finish_run.sh "$run2" copy.tsv >/dev/null
printf 'c001\tm01\tvalue\tOne of two samples fails QC\tread counting\t2 samples\tresults/m01_qc/20261101_counts/counts.tsv\t\ttsvcount:status=fail\t1\t\t\tunverified\t\t\tD-001\n' >> docs/state/claims_ledger.tsv
perl tools/check_claims.pl --update 2>/dev/null
git add -A; git commit -qm "two runs and one claim"

# ---- the contract's checks 1 and 2 ----------------------------------------
git clone -q --no-local "$inv/repo" "$tmp/elsewhere/clone"
clone="$tmp/elsewhere/clone"
standalone() { perl tools/check_standalone.pl > "$tmp/out" 2> "$tmp/err"; }
found() { grep -qP "^$1\t$2\t$3" "$tmp/out"; }
check "passes in the working copy" standalone
grep -v 'upstream' "$tmp/out" > "$tmp/original" || true
chmod -R u+w "$inv/work" "$inv/results"; mv "$inv" "$tmp/moved_away"
cd "$clone"
base=$(git rev-parse HEAD)
if standalone; then ok "passes in a clone without the data"; else bad "passes in a clone without the data"; cat "$tmp/out"; fi
check "same findings as in the working copy" cmp "$tmp/out" "$tmp/original"
check "changes nothing" bash -c '[ -z "$(git status --porcelain)" ]'
rm results/m01_qc/20261101_counts/counts.tsv
standalone && bad "fails without the evidence file" || ok "fails without the evidence file"
check "names the claim" found FAIL C1 c001

# ---- each rule, broken once -----------------------------------------------
reset() { git reset -q --hard "$base"; git clean -qfdx; }
# breaks <rule> <item regex> <commit?> <commands>
breaks() {
    reset; eval "$4"
    if [[ $3 == commit ]]; then git add -A -f; git commit -q --allow-empty -m broken; fi
    if standalone; then bad "$1: $4"
    elif found FAIL "$1" "$2"; then ok "$1 ($2)"
    else bad "$1: $4"; cat "$tmp/out" "$tmp/err"; fi
}
warns() { reset; eval "$3"; git add -A; git commit -q -m warn; if standalone && found WARN "$1" "$2"; then ok "warning $1 ($2)"; else bad "warning $1 ($2)"; cat "$tmp/out" "$tmp/err"; fi; }
R=runs/m01_qc/20261101_counts; E=results/m01_qc/20261101_counts; L=docs/state/claims_ledger.tsv; X=docs/reference/external_locations.tsv; O=docs/reference/data_provenance.tsv
breaks G1 new.txt no 'echo x > new.txt'
breaks G2 big.bin commit 'truncate -s 50000001 big.bin'
breaks G2 link commit 'ln -s /etc/hostname link'
breaks G2 pointer.txt commit 'printf "version https://git-lfs.github.com/spec/v1\n" > pointer.txt'
breaks G3 '\{raw\}' commit 'sed -i "s|^raw\t.*|raw\t/big/raw|" config/paths.tsv'
breaks G3 config/paths.local.tsv commit 'printf "raw\t/big/raw\n" > config/paths.local.tsv'
breaks G4 scripts/m01_qc/x.pl commit 'echo "open my \$f, q(<), \"/home/someone/x\";" > scripts/m01_qc/x.pl'
breaks G4 scripts/m01_qc/x.sh commit "echo 'cat $tmp/demo/work/x' > scripts/m01_qc/x.sh"
breaks C1 c001 commit "sed -i 's|results/m01_qc/20261101_counts/counts.tsv|results/m01_qc/none.tsv|' $L"
breaks C2 c001 commit "sed -i 's/^exit_status\t0/exit_status\t1/' $R/provenance.tsv"
breaks C2 c001 commit "echo x >> $E/counts.tsv"
breaks C2 c001 commit "git rm -rq $R"
breaks C3 c001 commit "sed -i 's|\tresults/m01|\t{results}/m01|' $L"
breaks C3 c001 commit "sed -i 's|\tresults/m01_qc/20261101_counts/counts.tsv|\t{raw}/reads.tsv|' $L"
breaks C4 c001 commit "perl -i -F'\t' -lane 'print join qq(\t), map { \$_ == 7 && \$. > 1 ? q() : \$F[\$_] } 0..15' $L"
breaks C5 c001 commit "sed -i 's/\t1\t\t\tverified/\t2\t\t\tverified/' $L"
breaks R1 "$R" commit "git rm -q $R/inputs.tsv"
breaks R1 "$R" commit "sed -i '/^perl/d' $R/tool_versions.tsv"
breaks R1 "$R" commit "echo 'conda activate other' >> $R/cmd.sh"
breaks R1 runs/m01_qc/20261101_counts commit "git rm -rq $R"
breaks R2 "$R" commit "sed -i '/^host/d' $R/provenance.tsv"
breaks R2 "$R" commit "sed -i 's/^code_clean\tyes/code_clean\tno/' $R/provenance.tsv"
breaks R3 "$R" no 'git checkout -q --orphan squashed; git commit -qm squashed'
breaks R4 "$R/run.log" commit "echo x >> $R/run.log"
breaks R5 "$R" commit "echo 'perl \"\$REPO/scripts/m01_qc/none.pl\"' >> $R/cmd.sh"
breaks R5 "$R" commit "echo 'cat \"\$REPO/../data/raw/reads.tsv\"' >> $R/cmd.sh"
breaks R6 "$R" commit "echo '{raw}/other.tsv' >> $R/inputs.tsv"
breaks R6 "$R" commit "echo '{external}/set/three.txt' >> $R/inputs.tsv"
breaks R6 "$R" commit "echo 'none' >> $R/inputs.tsv"
breaks R6 runs/m01_qc/20261102_second commit "sed -i 's|counts.tsv\t|other.tsv\t|' runs/m01_qc/20261102_second/inputs.tsv"
breaks R7 "$E/extra.tsv" commit "echo x > $E/extra.tsv"
breaks R7 results/m01_qc/loose.tsv commit "echo x > results/m01_qc/loose.tsv"
breaks D1 '\{raw\}/reads.tsv' commit "sed -i 's/\tprimary\t/\tother\t/' $X"
breaks D1 '\{external\}/set/' commit 'git rm -q docs/reference/checksums/external_set.sha256'
breaks D2 '\{raw\}/reads.tsv' commit "sed -i 's/not_deposited//' $X"
breaks D3 '\{results\}/m01_qc/20261101_counts/big.bin' commit "perl -i -pe 's/\t[0-9a-f]{64}\t/qq(\t).(q(0) x 64).qq(\t)/e if /big/' $X"
breaks D4 '\{raw\}/reads.tsv' commit "sed -i 2d $O"
breaks D4 '\{raw\}/reads.tsv' commit "sed -i 's/\tinvented\t/\t\t/' $O"

# evidence over 50 MB passes with a warning
reset; sum=$(awk '$2 == "big.bin" {print $1}' "$R/outputs.sha256")
warns C3 c002 "printf 'c002\tm01\tvalue\tx\ts\td\t{results}/m01_qc/20261101_counts/big.bin\t$sum\tline:1\t1\t\t\texternal_only\t\t\tD-001\n' >> $L"
warns C2 c002 "sum2=\$(sha256sum < config/paths.tsv | cut -c1-64); printf 'c002\tm01\tvalue\tx\ts\td\tconfig/paths.tsv\t%s\ttsv:key=repo:path\t.\t\t\tunverified\t\t\tD-001\n' \"\$sum2\" >> $L"
reset; echo 'my $d = "/data/x"; # abs-path-ok: test' > scripts/m01_qc/x.pl; git add -A; git commit -qm x
check "abs-path-ok exempts a line" standalone
git clone -q --depth 1 "file://$clone" "$tmp/shallow"
check "shallow clone gives exit 2" bash -c "cd '$tmp/shallow' && perl tools/check_standalone.pl; [ \$? -eq 2 ]"

echo "$pass passed, $fail failed"
[[ $fail -eq 0 ]]
