# Directory layout and data rules

Adopted as D-002. Paths are read from `config/paths.tsv`; scripts never hard-code an absolute path.

## Layout

```
<root>/
├── shared/                          # used by many investigations
│   ├── databases/<name>/<version>/  # readme.md: source, date, md5, command
│   ├── references/<organism>/<accession>/
│   └── envs/                        # exported conda env .yml files
└── __NAME__/
    ├── repo/                        # this git repository
    │   ├── README.md, 00_start_here.md
    │   ├── docs/                    # reference/, state/, modules/, sessions/
    │   ├── config/                  # paths.tsv (relative paths), specs
    │   ├── scripts/<module>/        # e.g. m01_qc/; shared code in scripts/lib/
    │   ├── tools/                   # record tools
    │   ├── workflow/                # Snakefile or Nextflow, if used
    │   ├── envs/                    # env .yml per module
    │   ├── tests/
    │   ├── runs/<module>/<run_id>/     # record of every finished run
    │   └── results/<module>/<run_id>/  # evidence, up to 50 MB per file
    ├── data/
    │   ├── raw/                     # read-only; md5sums.txt; never edited
    │   └── external/                # downloaded inputs
    ├── work/<module>/<run_id>/      # intermediates; regenerable; not backed up
    ├── results/<module>/<run_id>/   # promoted files over 50 MB
    └── scratch/                     # temporary; purge freely
```

## Rules

1. **Folders are named by module, not tool:** `m03_differential_expression/`, not `deseq2/`. Folder names match contracts and handoffs.
2. **Runs are immutable.** `run_id` is `YYYYMMDD_short_description`. `tools/new_run.sh <module> <description>` makes the directory and refuses to reuse one. Put the commands in `cmd.sh` and list every input in `inputs.tsv`. `tools/start_run.sh <run_dir>` launches it once, and refuses uncommitted code or an input it cannot trace. A failed run is finished as failed; a rerun gets a new directory and may use the failed run's outputs as inputs.
3. **Finish runs explicitly.** `tools/finish_run.sh <run_dir> [file ...]` checksums and write-protects the run and copies its record to `runs/`. Listed files are promoted to `results/` in this repository. A file over 50 MB needs `--external <file>`, which keeps it in the outside `results/` and registers it. `tools/promote_run.sh` adds files later. None of these replaces a file or commits anything.
4. **Cite exact runs.** The claims ledger and `external_locations.tsv` cite an exact run path, never a `latest` symlink. Evidence is `results/<module>/<run_id>/<file>`. Only files over 50 MB are cited as `{results}/<module>/<run_id>/<file>`; a small summary table is better, because a clone can check it.
5. **Raw data is protected and described.** After deposit: `md5sum` into `data/raw/md5sums.txt`, then `chmod -R a-w data/raw`. Register each raw or downloaded file with `tools/register_external.pl`, and record how it was made in `docs/reference/data_provenance.tsv`, one row per step from the sample. Write `unknown` where the origin is not known.
6. **Shared databases are versioned.** One directory per version, each with a `readme.md` from `shared/databases/readme_template.md`. A database is never updated in place.
7. **Backup by tier:** `repo/`, with run records and evidence, on the git remote; `data/` and `results/` backed up; `work/` and `scratch/` not backed up. When space runs short, delete from `scratch/`, then from `work/` runs whose outputs are finished.
8. **Retractions stay in place.** A retracted run is recorded in `docs/state/dead_ends.md`, not moved, so cited paths keep working. Deleting data needs an explicit decision.
9. **A clone is enough.** `tools/check_standalone.pl` lists anything a clone could not account for. It runs at every session close (`docs/reference/standalone_rules.md`).
