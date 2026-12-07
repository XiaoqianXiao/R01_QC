#!/bin/bash
#SBATCH --job-name=fs_stl
#SBATCH --partition=ckpt-all
#SBATCH --account=fang
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=4G
#SBATCH --time=24:00:00

set -euo pipefail

config="${1:?Configuration path required}"
shift
[[ -r "$config" ]] || { echo "ERROR: Cannot read config: $config" >&2; exit 2; }
source "$config"

# Override these paths through environment variables when needed.
CONTAINER_SIF="${CONTAINER_SIF:-${FREESURFER_IMAGE:-/gscratch/fang/resources/images/freesurfer.sif}}"
LICENSE_FILE="${LICENSE_FILE:-/mmfs1/home/xxqian/files/fs_license.txt}"
DERIVS_DIR="${DERIVS_DIR:-/gscratch/scrubbed/fanglab/xiaoqian/QC/derivatives/freesurfer}"
OUTPUT_DIR="${OUTPUT_DIR:-/gscratch/scrubbed/fanglab/xiaoqian/QC/derivatives/for3D/stl_mesh}"

if [[ ! -d "$DERIVS_DIR" ]]; then
    echo "ERROR: FreeSurfer directory does not exist: $DERIVS_DIR" >&2
    exit 1
fi
DERIVS_DIR="$(cd -- "$DERIVS_DIR" && pwd)"

for required_file in "$CONTAINER_SIF" "$LICENSE_FILE"; do
    if [[ ! -r "$required_file" ]]; then
        echo "ERROR: Required file is missing or unreadable: $required_file" >&2
        exit 1
    fi
done

shopt -s nullglob
subjects=()
if (( $# )); then
    for id in "$@"; do
        id="${id#sub-}"
        if [[ ! "$id" =~ ^[a-zA-Z0-9]+$ || ! -d "$DERIVS_DIR/sub-$id" ]]; then
            echo "ERROR: Invalid or missing subject: $id" >&2
            exit 2
        fi
        candidate="$DERIVS_DIR/sub-$id"
        duplicate=0
        for existing in "${subjects[@]}"; do [[ "$existing" != "$candidate" ]] || duplicate=1; done
        (( duplicate )) || subjects+=("$candidate")
    done
else
    for candidate in "$DERIVS_DIR"/sub-*; do
        [[ -d "$candidate" ]] && subjects+=("$candidate")
    done
fi
if (( ${#subjects[@]} == 0 )); then
    echo "ERROR: No subject directories found in $DERIVS_DIR" >&2
    exit 1
fi

module load apptainer 2>/dev/null || true
mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd -- "$OUTPUT_DIR" && pwd)"

apptainer_command=(apptainer exec)
for slurm_path in /var/run/slurm /var/spool/slurmd; do
    if [[ ! -e "$slurm_path" ]]; then
        echo "Skipping missing Slurm system bind: $slurm_path"
        apptainer_command+=(--no-mount "$slurm_path")
    fi
done

converted=0
skipped=0
for subject_dir in "${subjects[@]}"; do
    subject="${subject_dir##*/}"
    surf_dir="$subject_dir/surf"
    if [[ ! -f "$subject_dir/scripts/recon-all.done" || ! -r "$surf_dir/rh.pial" || ! -r "$surf_dir/lh.pial" ]]; then
        echo "SKIP $subject: recon-all is incomplete or a pial surface is missing" >&2
        skipped=$((skipped + 1))
        continue
    fi
    subject_out="$OUTPUT_DIR/$subject"
    mkdir -p "$subject_out"
    echo "Converting $subject"
    "${apptainer_command[@]}" \
    -B "${LICENSE_FILE}:/opt/freesurfer/license.txt:ro" \
    -B "${surf_dir}:/input:ro" \
    -B "${subject_out}:/output" \
    --env FS_LICENSE=/opt/freesurfer/license.txt \
    "$CONTAINER_SIF" \
    bash -euc '
        echo "Converting right hemisphere pial surface..."
        mris_convert "$1/rh.pial" "$2/rh.stl"
        echo "Converting left hemisphere pial surface..."
        mris_convert "$1/lh.pial" "$2/lh.stl"
    ' bash /input /output
    converted=$((converted + 1))
done

echo "Converted $converted subjects; skipped $skipped. Output: $OUTPUT_DIR"
(( converted > 0 )) || exit 1
