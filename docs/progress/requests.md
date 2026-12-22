# Requests

## From A2, for the core

- `rust/core/src/engine.rs`, `fn saved`: a post with several files comes as several `main` files (and several `thumb`), but
  `all.retain(|f| !(f.role == role && (role != "part" || f.name == name)))` runs for each of them and takes away the one before, so only
  the last picture of a post is kept. Take the old ones of a role away once, before the loop: collect the roles in `r["files"]`, `retain`
  on them (for `part` by name), then push all. A test with three `main` and one `thumb` shows it.
- `rust/core/src/settings.rs`: a setting `sound_only`, `false` at first, in `first` and in `NAMES`: of a music video only the sound is
  kept ("sound only for songs" in the plan). `Saver` reads it already.
