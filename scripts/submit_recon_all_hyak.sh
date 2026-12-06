#!/usr/bin/env bash
set -euo pipefail

usage() { echo "Usage: bash scripts/submit_recon_all_hyak.sh CONFIG_ENV [subID ...]"; }
if [[ ${1:-} == -h || ${1:-} == --help ]]; then usage; exit 0; fi
if [[ $# -lt 1 ]]; then usage >&2; exit 2; fi
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="$1"; shift
[[ "$config" == /* ]] || config="$repo_dir/$config"
[[ -r "$config" ]] || { echo "ERROR: Cannot read config: $config" >&2; exit 2; }
source "$config"
bids_dir="${BIDS_DIR:?Set BIDS_DIR in config}"
out_dir="${FREESURFER_OUT:-${QC_ROOT}/derivatives/freesurfer}"
log_dir="${FREESURFER_LOG_DIR:-${QC_ROOT}/logs/recon-all}"
image="${FREESURFER_IMAGE:-/gscratch/fang/resources/images/freesurfer.sif}"
license="${FREESURFER_LICENSE:-/mmfs1/home/xxqian/files/fs_license.txt}"
[[ -d "$bids_dir" && -r "$image" && -r "$license" ]] || { echo "ERROR: Check BIDS_DIR, FREESURFER_IMAGE and FREESURFER_LICENSE." >&2; exit 2; }
command -v sbatch >/dev/null || { echo "ERROR: sbatch unavailable" >&2; exit 127; }
shopt -s nullglob
subjects=()
if (( $# )); then
  for id in "$@"; do
    id="${id#sub-}"
    [[ "$id" =~ ^[a-zA-Z0-9]+$ && -d "$bids_dir/sub-$id" ]] || { echo "ERROR: Invalid or missing subject: $id" >&2; exit 2; }
    candidate="$bids_dir/sub-$id"
    duplicate=0
    for existing in "${subjects[@]}"; do [[ "$existing" != "$candidate" ]] || duplicate=1; done
    (( duplicate )) || subjects+=("$candidate")
  done
else
  for dir in "$bids_dir"/sub-*; do [[ -d "$dir" ]] && subjects+=("$dir"); done
fi
mkdir -p "$log_dir/slurm" "$out_dir"
manifest="$log_dir/recon_all_$(date +%Y%m%d_%H%M%S)_$$.tsv"
pending=()
for dir in "${subjects[@]}"; do
  subject="${dir##*/}"
  # Include both single-session and session-based BIDS layouts.
  scans=("$dir"/anat/*_T1w.nii "$dir"/anat/*_T1w.nii.gz "$dir"/ses-*/anat/*_T1w.nii "$dir"/ses-*/anat/*_T1w.nii.gz)
  if (( ${#scans[@]} != 1 )); then
    echo "SKIP $subject: found ${#scans[@]} T1w images; expected exactly one" >&2
  elif [[ -f "$out_dir/$subject/scripts/recon-all.done" ]]; then
    echo "SKIP $subject: already complete"
  elif [[ -e "$out_dir/$subject" ]]; then
    echo "SKIP $subject: existing incomplete output requires review" >&2
  else
    pending+=("$subject"$'\t'"${scans[0]}")
  fi
done
if (( ${#pending[@]} == 0 )); then echo "No eligible subjects to submit."; exit 0; fi
printf '%s\n' "${pending[@]}" > "$manifest"
concurrency="${FREESURFER_ARRAY_CONCURRENCY:-0}"
[[ "$concurrency" =~ ^[0-9]+$ ]] || { echo "ERROR: FREESURFER_ARRAY_CONCURRENCY must be nonnegative" >&2; exit 2; }
array="0-$((${#pending[@]} - 1))"
(( concurrency == 0 )) || array+="%$concurrency"
sbatch --array="$array" --account="${HYAK_ACCOUNT:-fang}" --partition="${HYAK_PARTITION:-ckpt-all}" \
  --time="${FREESURFER_HYAK_TIME:-48:00:00}" --cpus-per-task="${FREESURFER_THREADS:-8}" \
  --mem="${FREESURFER_MEM:-32G}" --output="$log_dir/slurm/recon_%A_%a.out" \
  --error="$log_dir/slurm/recon_%A_%a.err" "$repo_dir/scripts/run_recon_all_hyak.sbatch" "$config" "$manifest"
echo "Submitted ${#pending[@]} subjects; manifest: $manifest"
