# Checksum lists

One list per folder registered in `external_locations.tsv` (paths ending in `/`), written by `tools/register_external.pl`. To check a folder: `cd` into it, then `sha256sum -c <this folder>/<list>.sha256`.
