#!/usr/bin/env bash
# test_template.sh -- end-to-end test of the template in a temporary root
#   bash tests/test_template.sh        (from the template directory)
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
tmp=$(cd "$(mktemp -d)" && pwd -P); trap 'chmod -R u+w "$tmp"; rm -rf "$tmp"' EXIT
pass=0; fail=0
ok()  { echo "ok   $1"; pass=$((pass+1)); }
bad() { echo "FAIL $1"; fail=$((fail+1)); }
check() { local d=$1; shift; if "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
refuse() { local d=$1; shift; if "$@" >/dev/null 2>&1; then bad "$d"; else ok "$d"; fi; }

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.org GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.org
check "create investigation" "$here/new_investigation.sh" --root "$tmp" demo_rnaseq
inv="$tmp/demo_rnaseq"; repo="$inv/repo"
refuse "refuse existing investigation" "$here/new_investigation.sh" --root "$tmp" demo_rnaseq
check "second investigation shares shared/" "$here/new_investigation.sh" --root "$tmp" demo_two
for d in data/raw data/external work results scratch repo/docs/state repo/tools; do check "dir $d" test -d "$inv/$d"; done
check "no placeholders left" bash -c "! grep -rl '__NAME__\|__DATE__\|__ROOT__' '$repo' --exclude-dir=.git"
check "paths.tsv is relative" grep -q "^work	../work$" "$repo/config/paths.tsv"
check "first commit made" git -C "$repo" rev-parse HEAD
check "exactly nine customize tags" bash -c "[ \$(grep -rn --exclude-dir=.git 'TODO(customize)' '$repo' | wc -l) -eq 9 ]"
check "setup script lists the tags" bash -c "'$here/new_investigation.sh' --root '$tmp' demo_three 2>&1 | grep -c 'TODO(customize)' | grep -qx 10"
check "tags in the six expected files" bash -c "[ \"\$(cd '$repo' && grep -rl --exclude-dir=.git 'TODO(customize)' . | LC_ALL=C sort | tr '\n' ' ')\" = './00_start_here.md ./CITATION.cff ./README.md ./docs/reference/analysis_guardrails.md ./docs/state/current_status.md ./docs/state/open_questions.md ' ]"

cd "$repo"
check "new module" tools/new_module.sh m01_qc
refuse "refuse reused module number" tools/new_module.sh m01_other
check "contract created" grep -q '^# m01 qc: contract' docs/modules/m01_qc/contract.md
git add -A && git commit -qm "open m01_qc"

run_dir=$(tools/new_run.sh m01_qc read_counts 20261101)
check "run dir created" test -f "$run_dir/provenance.tsv"
refuse "refuse reused run" tools/new_run.sh m01_qc read_counts 20261101
refuse "refuse bad module name" tools/new_run.sh qc read_counts
cat >> "$run_dir/cmd.sh" <<'CMD'
printf 'tool\tversion\nbash\t%s\n' "$BASH_VERSION" > tool_versions.tsv
echo start; echo problem >&2
printf 'sample\treads\tstatus\nS01\t1200\tpass\nS02\t800\tfail\n' > counts.tsv
mkdir sub; echo a > sub/a.txt; echo b > sub/b.txt
truncate -s 50000001 sub/big.bin
CMD
unset CONDA_DEFAULT_ENV
refuse "refuse launch with inputs undeclared" tools/start_run.sh "$run_dir"
refuse "refuse finishing before launch" tools/finish_run.sh "$run_dir"
printf 'none\t\n' >> "$run_dir/inputs.tsv"
echo x > scripts/m01_qc/new.pl
refuse "refuse launch with uncommitted code" tools/start_run.sh "$run_dir"
rm scripts/m01_qc/new.pl
check "launch" tools/start_run.sh "$run_dir"
check "log has STDOUT and STDERR" bash -c "grep -q '^start' '$run_dir/run.log' && grep -q '^problem' '$run_dir/run.log'"
check "run records commit" grep -q "^repo_commit	$(git rev-parse HEAD)$" "$run_dir/provenance.tsv"
check "run records exit status" grep -q "^exit_status	0$" "$run_dir/provenance.tsv"
refuse "refuse second launch" tools/start_run.sh "$run_dir"
refuse "refuse large file without --external" tools/finish_run.sh "$run_dir" counts.tsv sub/big.bin
check "refusal changed nothing" bash -c "[ ! -e '$run_dir/outputs.sha256' ] && [ ! -e runs/m01_qc ]"
refuse "refuse small file with --external" tools/finish_run.sh "$run_dir" --external counts.tsv
cp "$run_dir/cmd.sh" "$tmp/cmd.keep"; echo '# edited' >> "$run_dir/cmd.sh"
refuse "refuse cmd.sh edited after launch" tools/finish_run.sh "$run_dir"
cp "$tmp/cmd.keep" "$run_dir/cmd.sh"
check "finish and promote, two files in a subfolder" tools/finish_run.sh "$run_dir" counts.tsv sub/a.txt sub/b.txt --external sub/big.bin
check "run write-protected" bash -c "! touch '$run_dir/x' 2>/dev/null"
check "every output checksum verifies" bash -c "cd '$run_dir' && sha256sum --quiet -c outputs.sha256"
refuse "refuse finishing twice" tools/finish_run.sh "$run_dir"
rec="$repo/runs/m01_qc/20261101_read_counts"; dest="$repo/results/m01_qc/20261101_read_counts"; out="$inv/results/m01_qc/20261101_read_counts"
check "record in the repository" bash -c "cd '$rec' && ls cmd.sh inputs.tsv outputs.sha256 provenance.tsv run.log tool_versions.tsv"
check "promoted files in the repository" test -f "$dest/counts.tsv" -a -f "$dest/sub/b.txt"
check "large file outside only" test -f "$out/sub/big.bin" -a ! -e "$dest/sub/big.bin"
check "large file registered" grep -q "^{results}/m01_qc/20261101_read_counts/sub/big.bin	.*	50000001	" docs/reference/external_locations.tsv
# expected modes come from new files and folders made here: umask, setgid or default ACL
mkdir "$tmp/plain" "$tmp/protected"; chmod a-w "$tmp/protected"; : > "$tmp/plain/f"
check "permissions are those of new files" bash -c "same() { [ \$(stat -c %a \"\$1\") = \$(stat -c %a \"\$2\") ]; }; same '$rec' '$tmp/plain' && same '$dest/sub' '$tmp/plain' && same '$rec/cmd.sh' '$tmp/plain/f' && same '$dest/counts.tsv' '$tmp/plain/f'"
check "outside folder readable, not writable" bash -c "[ \$(stat -c %a '$out') = \$(stat -c %a '$tmp/protected') ]"
check "no staging left" bash -c "! find '$repo' '$inv/results' -name '.staging_*' | grep -q ."
check "promoting again is harmless" tools/promote_run.sh "$run_dir" counts.tsv
echo changed >> "$dest/counts.tsv"
refuse "refuse replacing a different file" tools/promote_run.sh "$run_dir" counts.tsv
cp "$run_dir/counts.tsv" "$dest/counts.tsv"

# interrupted and failed runs
run2=$(tools/new_run.sh m01_qc fails 20261102); printf 'none\t\n' >> "$run2/inputs.tsv"
printf 'bash\t5\n' >> "$run2/tool_versions.tsv"; echo 'exit 3' >> "$run2/cmd.sh"
check "failure status passed on" bash -c "tools/start_run.sh '$run2'; [ \$? -eq 3 ]"
check "failed run can be finished" tools/finish_run.sh "$run2"
run3=$(tools/new_run.sh m01_qc killed 20261103); printf 'none\t\n' >> "$run3/inputs.tsv"
printf 'bash\t5\n' >> "$run3/tool_versions.tsv"
tools/start_run.sh "$run3" >/dev/null 2>&1; sed -i '/^ended\|^exit_status/d' "$run3/provenance.tsv"
refuse "refuse a run with no exit status" tools/finish_run.sh "$run3"
check "finish with --interrupted" tools/finish_run.sh --interrupted "$run3"
chmod -R u+w "$repo/runs/m01_qc/20261103_killed"; rm -r "$repo/runs/m01_qc/20261103_killed"
check "finishing resumes if the record is missing" tools/finish_run.sh "$run3"

# environments, with a stand-in for conda
printf '#!/usr/bin/env bash\necho "name: ${5:-active}"\n' > "$tmp/conda"; chmod +x "$tmp/conda"
run4=$(tools/new_run.sh m01_qc envs 20261104); printf 'none\t\n' >> "$run4/inputs.tsv"
echo 'false && conda activate other || true' >> "$run4/cmd.sh"
refuse "refuse an environment not exported" env CONDA_DEFAULT_ENV=main CONDA_EXE="$tmp/conda" tools/start_run.sh "$run4"
check "launch with two environments" env CONDA_DEFAULT_ENV=main CONDA_EXE="$tmp/conda" tools/start_run.sh "$run4" --env other
check "both environments recorded" bash -c "tools/finish_run.sh '$run4' && cd '$repo/runs/m01_qc/20261104_envs' && ls env.yml env_other.yml"

# cite the promoted file in the ledger; and an outside file
mkdir -p "$inv/results/hand"; cp "$run_dir/counts.tsv" "$inv/results/hand/"
printf 'c001\tm01\tvalue\tOne of two samples fails QC\tread counting\t2 samples\t{results}/hand/counts.tsv\t\ttsvcount:status=fail\t1\t\t\texternal_only\t\t\tD-001\n' >> docs/state/claims_ledger.tsv
printf 'c002\tm01\tinterpretation\tS02 is unusable\t\t\t\t\t\t\tc001\tS02 passes QC on resequencing\tunverified\t\t\tD-001\n' >> docs/state/claims_ledger.tsv
check "ledger checks pass" perl tools/check_claims.pl --update
check "ledger row keeps external_only and is checked" grep -qP "^c001.*\texternal_only\t\d{4}-" docs/state/claims_ledger.tsv
printf 'key\tpath\nresults\t/nonexistent\n' > "$tmp/elsewhere.tsv"
check "external row is NOTE where unreachable" bash -c "perl tools/check_claims.pl --paths '$tmp/elsewhere.tsv' --log '$tmp/x.log' 2>&1 | grep -q 'NOTE 1'"
check "interpretation BLOCKED where unreachable" grep -qP "^c002\tinterpretation\t\w+\tBLOCKED" "$tmp/x.log"
refuse "unknown path key is an error" perl tools/check_claims.pl --paths /dev/null --log "$tmp/y.log"
check "checker tests" prove -Q tools/test_check_claims.t
check "inventory with scan" perl tools/make_data_inventory.pl --scan results
check "inventory lists outside file" grep -q "$out/sub/big.bin" docs/reference/data_inventory.tsv

# path readers agree, from any folder, with and without a local override
readers() {   # label, key, expected path
    check "$1: Paths.pm" bash -c "cd / && [ \"\$(perl -I'$repo/scripts/lib' -MPaths=path_for -e 'print path_for(q($2))')\" = '$3' ]"
    check "$1: paths_lookup.sh" bash -c "cd / && source '$repo/tools/paths_lookup.sh' && [ \"\$(path_for $2)\" = '$3' ]"
    if command -v Rscript >/dev/null; then
        check "$1: paths.R" bash -c "cd / && [ \"\$(Rscript -e 'source(\"$repo/scripts/lib/paths.R\"); cat(path_for(\"$2\"))')\" = '$3' ]"
    else echo "skip $1: paths.R (no Rscript)"; fi
}
readers "relative path" shared_databases "$tmp/shared/databases"
printf 'key\tpath\nraw\t/elsewhere/raw\n' > config/paths.local.tsv
readers "local override" raw /elsewhere/raw
readers "key without override" work "$inv/work"
check "local override ignored by git" git check-ignore -q config/paths.local.tsv

echo "$pass passed, $fail failed"
[[ $fail -eq 0 ]]
