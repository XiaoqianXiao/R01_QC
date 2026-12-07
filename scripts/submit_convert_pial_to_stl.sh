#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="${1:-}"
if [[ -z "$config" || "$config" == -h || "$config" == --help ]]; then
    echo "Usage: bash scripts/submit_convert_pial_to_stl.sh CONFIG_ENV [subID ...]"
    [[ -n "$config" ]] && exit 0 || exit 2
fi
shift
[[ "$config" == /* ]] || config="$repo_dir/$config"
[[ -r "$config" ]] || { echo "ERROR: Cannot read config: $config" >&2; exit 2; }
source "$config"
log_dir="${CONVERT_FS_STL_LOG_DIR:-${LOG_DIR:-${QC_ROOT:?Set QC_ROOT in config}/logs}/convert-fs-stl}"
command -v sbatch >/dev/null || { echo "ERROR: sbatch unavailable" >&2; exit 127; }
mkdir -p "$log_dir/slurm"
sbatch --account="${HYAK_ACCOUNT:-fang}" --partition="${HYAK_PARTITION:-ckpt-all}" \
    --output="$log_dir/slurm/convert_%x_%A.out" \
    --error="$log_dir/slurm/convert_%x_%A.err" \
    "$repo_dir/scripts/run_convert_pial_to_stl.sbatch" "$config" "$@"
