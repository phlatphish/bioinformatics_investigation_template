#!/usr/bin/env bash
# new_run.sh -- create a run directory, ready to edit and launch
#
#   tools/new_run.sh <module> <description> [YYYYMMDD]
#   e.g. tools/new_run.sh m01_qc fastqc_all_samples
#
# Creates work/<module>/<YYYYMMDD>_<description>/ (refuses an existing one) with:
#   cmd.sh              the run's command script: edit it
#   inputs.tsv          path, role: one row per input, or the single path 'none'
#   tool_versions.tsv   tool, version: needed only when no conda env is active
#   provenance.tsv      run_id, module, created; completed by the other tools
# Then: tools/start_run.sh <run_dir>, and tools/finish_run.sh <run_dir> [file ...]
# Prints the run directory path.
set -euo pipefail
source "$(dirname "$0")/paths_lookup.sh"

[[ $# -ge 2 && $# -le 3 ]] || { sed -n '2,13p' "$0" >&2; exit 2; }
module=$1; desc=$2; day=${3:-$(date +%Y%m%d)}
[[ $module =~ ^m[0-9]{2}_[a-z0-9_]+$ ]] || { echo "module must look like m01_qc" >&2; exit 2; }
[[ $desc =~ ^[a-z0-9_]+$ ]] || { echo "description: lowercase letters, digits and underscores only" >&2; exit 2; }
[[ $day =~ ^[0-9]{8}$ ]] || { echo "date must be YYYYMMDD" >&2; exit 2; }

run_id="${day}_${desc}"
work=$(path_for work)
[[ ! -e $_repo_root/runs/$module/$run_id ]] || { echo "a finished run has this name: runs/$module/$run_id" >&2; exit 1; }
mkdir -p "$work/$module"
run_dir="$work/$module/$run_id"
mkdir "$run_dir" 2>/dev/null || { echo "run directory exists, refusing to reuse: $run_dir" >&2; exit 1; }

printf 'field\tvalue\nrun_id\t%s\nmodule\t%s\ncreated\t%s\n' \
    "$run_id" "$module" "$(date -Iseconds)" > "$run_dir/provenance.tsv"
printf 'path\trole\n' > "$run_dir/inputs.tsv"
printf 'tool\tversion\n' > "$run_dir/tool_versions.tsv"
cat > "$run_dir/cmd.sh" <<CMD
#!/usr/bin/env bash
# $module $run_id
# Launch with tools/start_run.sh, which sets REPO, works in this directory and
# writes run.log. Name repository files as "\$REPO/...", and find data with
# path_for, so that the commands work wherever the repository is.
set -euo pipefail
source "\$REPO/tools/paths_lookup.sh"
# record tool versions first, e.g.:
# fastqc --version
# then the commands, e.g.:
# perl "\$REPO/scripts/$module/<script>.pl" "\$(path_for raw)/<file>" > <output>
CMD
echo "$run_dir"
