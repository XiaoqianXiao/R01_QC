#!/usr/bin/env bash
#SBATCH --job-name=recon-all
#SBATCH --nodes=1
#SBATCH --ntasks=1
set -euo pipefail
[[ $# -eq 2 && -n ${SLURM_ARRAY_TASK_ID:-} ]] || { echo "ERROR: Expected CONFIG_ENV, manifest, and Slurm array index" >&2; exit 2; }
source "$1"
row="$(sed -n "$((SLURM_ARRAY_TASK_ID + 1))p" "$2")"
IFS=$'\t' read -r subject scan <<< "$row"
[[ "$subject" =~ ^sub-[a-zA-Z0-9]+$ && -r "$scan" ]] || { echo "ERROR: Invalid manifest row: $row" >&2; exit 2; }
out_dir="${FREESURFER_OUT:-${QC_ROOT}/derivatives/freesurfer}"
image="${FREESURFER_IMAGE:-/gscratch/fang/images/freesurfer.sif}"
license="${FREESURFER_LICENSE:-/mmfs1/home/xxqian/files/fs_license.txt}"
[[ ! -e "$out_dir/$subject" ]] || { echo "ERROR: Output exists for $subject; review before rerunning" >&2; exit 2; }
module load apptainer 2>/dev/null || true
command -v apptainer >/dev/null || { echo "ERROR: apptainer unavailable" >&2; exit 127; }
scan_name="${scan##*/}"
apptainer exec -B "${scan%/*}:/input:ro" -B "$out_dir:/subjects" \
  -B "$license:/opt/freesurfer/license.txt:ro" --env FS_LICENSE=/opt/freesurfer/license.txt \
  "$image" recon-all -sd /subjects -subjid "$subject" -i "/input/$scan_name" \
  -all -parallel -openmp "${SLURM_CPUS_PER_TASK:-8}"
