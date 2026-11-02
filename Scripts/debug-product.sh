# Shared Debug product location. Source this after choosing the repo root.
# Set MOSAIC_ROOT to an absolute path to point at a worktree; otherwise the
# paths are relative to the current directory.
# POSIX, so Scripts/run (zsh) and Scripts/verify (bash) can both source it.
# shellcheck disable=SC2034

if [ -n "${MOSAIC_ROOT:-}" ]; then
  mosaic_root=$MOSAIC_ROOT
else
  mosaic_root=.
fi
mosaic_derived=$mosaic_root/.build/DerivedData
mosaic_debug_app=$mosaic_derived/Build/Products/Debug/Mosaic.app
