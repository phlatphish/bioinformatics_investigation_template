# Evidence

Files cited by the claims ledger, up to 50 MB each, in `results/<module>/<run_id>/`. `tools/finish_run.sh` and `tools/promote_run.sh` put them here; don't add files by hand. Each must match the checksum in `runs/<module>/<run_id>/outputs.sha256`.

Larger files stay in the investigation's own `results/` folder outside git, are cited as `{results}/...`, and have a row in `docs/reference/external_locations.tsv`.
