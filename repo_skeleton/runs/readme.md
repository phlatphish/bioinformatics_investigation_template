# Run records

One folder per finished run, `runs/<module>/<run_id>/`, written by `tools/finish_run.sh`. Don't edit them: `tools/check_standalone.pl` compares each file with the run's checksums. The outputs themselves are in the run directory outside git.

| File | Content |
|---|---|
| `cmd.sh` | The exact commands. `$REPO` is the repository, set by `tools/start_run.sh` |
| `provenance.tsv` | Times, host, user, repository commit, checksum of `cmd.sh`, conda environment, exit status |
| `inputs.tsv` | Every input: a repository file, `{work}/<module>/<run_id>/<file>` from an earlier run, or a `{key}/...` path in `external_locations.tsv`. `none` if there are none |
| `env.yml`, `env_<name>.yml` | Conda environments used |
| `tool_versions.tsv` | Tools and versions, needed when no conda environment was active |
| `run.log` | Everything the run printed |
| `outputs.sha256` | Checksum of every file in the run directory |

To repeat a run: check out its `repo_commit`, recreate the environment, put the inputs in place, and run its `cmd.sh` as a new run.
