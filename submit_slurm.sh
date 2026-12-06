#!/usr/bin/env bash
# Submit one Slurm array task per sample, then a summary job. Run on a login node.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

usage() { echo "Usage: bash submit_slurm.sh -i READS_FOLDER -o RESULTS_FOLDER [-c MIN_CONTIG] [-s]"; }

INPUT=""
OUTPUT=""
EXTRA=()
SKIP=0
while getopts "i:o:c:sh" opt; do
    case $opt in
        i) INPUT=$OPTARG ;;
        o) OUTPUT=$OPTARG ;;
        c) EXTRA+=(-c "$OPTARG") ;;
        s) EXTRA+=(-s); SKIP=1 ;;
        h) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
done
[[ -n $INPUT && -n $OUTPUT ]] || { usage; exit 1; }

load_settings
command -v sbatch >/dev/null || die "sbatch not found. On a computer without Slurm use run_pipeline.sh"

echo "Checking tools and databases..."
check=(--check-only)
(( SKIP )) && check+=(--no-checkm)
bash "$SCRIPT_DIR/setup.sh" "${check[@]}" || die "setup is incomplete. Run: bash setup.sh"

mkdir -p "$OUTPUT/slurm_logs"
OUTPUT=$(realpath "$OUTPUT")
INPUT=$(realpath "$INPUT")

# validates the read files and prints one sample name per line
bash "$SCRIPT_DIR/run_pipeline.sh" -i "$INPUT" -o "$OUTPUT" -l >"$OUTPUT/samples.txt"
n=$(wc -l <"$OUTPUT/samples.txt")
n=$((n))

echo "Samples ($n):"
sed 's/^/  /' "$OUTPUT/samples.txt"
echo "Per sample: $CPUS CPUs, $MEM_GB GB, $TIME; up to $MAX_PARALLEL at once"
read -r -p "Submit these jobs? [y/N]: " answer || answer=""
[[ $answer == [yY] ]] || { echo "Nothing submitted."; exit 0; }

common=(--parsable --ntasks=1)
[[ -n $ACCOUNT ]] && common+=(--account="$ACCOUNT")
[[ -n $PARTITION ]] && common+=(--partition="$PARTITION")
[[ -n $EMAIL ]] && common+=(--mail-user="$EMAIL" --mail-type=END,FAIL)

spades_mem=$((MEM_GB * 9 / 10))
printf -v run '%q ' bash "$SCRIPT_DIR/run_pipeline.sh" -i "$INPUT" -o "$OUTPUT" \
    -t "$CPUS" -m "$spades_mem" ${EXTRA[@]+"${EXTRA[@]}"}
printf -v list '%q' "$OUTPUT/samples.txt"

array_job=$(sbatch "${common[@]}" --job-name=bwgs --array="1-$n%$MAX_PARALLEL" \
    --cpus-per-task="$CPUS" --mem="${MEM_GB}G" --time="$TIME" \
    --output="$OUTPUT/slurm_logs/%x_%A_%a.log" \
    --wrap="$run -n \"\$(sed -n \"\${SLURM_ARRAY_TASK_ID}p\" $list)\"")
array_job=${array_job%%;*}

printf -v summary '%q ' bash "$SCRIPT_DIR/run_pipeline.sh" -i "$INPUT" -o "$OUTPUT" -r
summary_job=$(sbatch "${common[@]}" --job-name=bwgs_summary --dependency="afterany:$array_job" \
    --cpus-per-task=1 --mem=4G --time=00:30:00 \
    --output="$OUTPUT/slurm_logs/%x_%j.log" --wrap="$summary")

echo "Submitted: analysis array $array_job, summary job ${summary_job%%;*}"
echo "Follow with: squeue -u \$USER"
