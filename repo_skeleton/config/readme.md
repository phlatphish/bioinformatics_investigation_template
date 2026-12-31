# Config

- `paths.tsv`: where data are, as paths relative to the repository. Scripts read it through `scripts/lib/Paths.pm` (Perl), `scripts/lib/paths.R` (R) or `tools/paths_lookup.sh` (shell).
- `paths.local.tsv`: optional, ignored by git. Same two columns. Give only the keys that differ on this machine, e.g. `raw`, then a tab, then `/big_disk/project/raw`.
- Specs for each module, as tab-separated files named `<module>_<what>.tsv`.

Keep absolute paths out of `paths.tsv`; `tools/check_standalone.pl` fails on them. To use a completely different table for one command, set `INVESTIGATION_PATHS=<file>`; it replaces both files.

On a machine without the data, ledger rows marked `external_only` report NOTE instead of FAIL.
