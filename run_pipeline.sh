#!/usr/bin/env bash
# Bacterial isolate WGS pipeline (paired-end Illumina) for HPC or any Linux computer.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

INPUT=""
OUTPUT=""
THREADS=$(nproc)
MEM=$(awk '/MemTotal/ {m=int($2/1048576)-1; if (m<4) m=4; print m}' /proc/meminfo)
MIN_CONTIG=500
RUN_CHECKM=1
LIST_ONLY=0
REPORT_ONLY=0
ONLY_SAMPLE=""

usage() {
    cat <<EOF
Usage: bash run_pipeline.sh -i READS_FOLDER -o RESULTS_FOLDER [options]

  -i DIR   folder with paired FASTQ files (searched including subfolders)
  -o DIR   results folder (run the same command again to resume)
  -t INT   threads (default: $THREADS)
  -m INT   memory limit for SPAdes in GB (default: $MEM)
  -c INT   minimum contig length in bp (default: $MIN_CONTIG)
  -s       skip CheckM2
  -n NAME  analyse only this sample (used by Slurm; no summary)
  -l       only list the samples found
  -r       only rebuild summary.tsv and software_versions.txt
  -h       show this help
EOF
}

while getopts "i:o:t:m:c:n:lrsh" opt; do
    case $opt in
        i) INPUT=$OPTARG ;;
        o) OUTPUT=$OPTARG ;;
        t) THREADS=$OPTARG ;;
        m) MEM=$OPTARG ;;
        c) MIN_CONTIG=$OPTARG ;;
        s) RUN_CHECKM=0 ;;
        n) ONLY_SAMPLE=$OPTARG ;;
        l) LIST_ONLY=1 ;;
        r) REPORT_ONLY=1 ;;
        h) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
done

[[ -n $INPUT && -n $OUTPUT ]] || { usage; exit 1; }
[[ -d $INPUT ]] || die "input folder not found: $INPUT"
load_settings

INPUT=$(realpath "$INPUT")
mkdir -p "$OUTPUT"
OUTPUT=$(realpath "$OUTPUT")

# ---------- find samples ----------
declare -A R1S=() R2S=() LANES=()   # several lanes: one file per line
while IFS= read -r -d '' r1; do
    file=$(basename "$r1")
    [[ $file =~ ^(.+)(_R1_001|_R1|_1)\.(fastq|fq)\.gz$ ]] || continue
    stem=${BASH_REMATCH[1]}
    tag=${BASH_REMATCH[2]}
    ext=${BASH_REMATCH[3]}
    r2="$(dirname "$r1")/${stem}${tag/1/2}.${ext}.gz"
    [[ -s $r2 ]] || die "missing or empty R2 file for $r1"
    sample=$(sed -E 's/(_S[0-9]+)?(_L[0-9]{3})?$//' <<<"$stem")
    [[ $sample =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "use only letters, numbers, . _ - in names: $file"
    lane=none
    [[ $stem =~ _(L[0-9]{3})$ ]] && lane=${BASH_REMATCH[1]}
    if [[ -z ${R1S[$sample]:-} ]]; then
        R1S[$sample]=$r1
        R2S[$sample]=$r2
        LANES[$sample]=$lane
    else
        # only different lanes of one sample may share a name
        [[ $lane != none && " ${LANES[$sample]} " != *" none "* && " ${LANES[$sample]} " != *" $lane "* ]] ||
            die "two read pairs give the sample name '$sample' (rename files): $r1"
        R1S[$sample]+=$'\n'$r1
        R2S[$sample]+=$'\n'$r2
        LANES[$sample]+=" $lane"
    fi
done < <(find "$INPUT" \( -type f -o -type l \) \( -name '*.fastq.gz' -o -name '*.fq.gz' \) -print0 | sort -z)

(( ${#R1S[@]} > 0 )) || die "no read pairs found (expected names like Sample_R1.fastq.gz / Sample_R2.fastq.gz)"
mapfile -t SAMPLES < <(printf '%s\n' "${!R1S[@]}" | sort)

if (( LIST_ONLY )); then
    printf '%s\n' "${SAMPLES[@]}"
    exit 0
fi

write_report() {
    core python3 "$SCRIPT_DIR/scripts/summarize.py" "$OUTPUT" "${SAMPLES[@]}"
    local env t
    {
        echo "Report date: $(date -Iseconds)"
        echo "Minimum contig: $MIN_CONTIG bp"
        echo "Modules: ${MODULES:-none}"
        for env in "${ENVS[@]}"; do
            echo
            echo "## $env"
            if has_env "$env" && ! existing "${ENV_TOOLS[$env]##* }"; then
                "$MM" list -p "$MAMBA_ROOT_PREFIX/envs/$env"
            else
                for t in ${ENV_TOOLS[$env]}; do
                    if existing "$t"; then
                        echo "$t: ${TOOL_ENV[$t]}/bin/$t"
                    else
                        echo "$t: $(command -v "$t" || echo 'not found')"
                    fi
                    tool "$env" "$t" --version 2>&1 | head -n 2 || true
                done
            fi
        done
    } >"$OUTPUT/software_versions.txt"
    echo "Summary table: $OUTPUT/summary.tsv"
}

if (( REPORT_ONLY )); then
    write_report
    exit 0
fi

# ---------- check tools and databases (nothing is downloaded here) ----------
for env in "${ENVS[@]}"; do
    (( ! RUN_CHECKM )) && [[ $env == bwgs-checkm ]] && continue
    missing=$(missing_tools "$env")
    [[ -z $missing ]] || die "missing tools: $missing. Run: bash setup.sh"
done
CHECKM_DB=""
if (( RUN_CHECKM )); then
    CHECKM_DB=$(find_checkm_db)
    [[ -n $CHECKM_DB ]] || die "CheckM2 database not found. Run: bash setup.sh (or use -s to skip CheckM2)"
fi

[[ -s $BAKTA_DB/version.json ]] || die "Bakta database not found in $BAKTA_DB. Run: bash setup.sh"

if [[ -n $ONLY_SAMPLE ]]; then
    [[ -n ${R1S[$ONLY_SAMPLE]:-} ]] || die "sample not found: $ONLY_SAMPLE"
    SAMPLES=("$ONLY_SAMPLE")
fi

echo "Samples to analyse: ${#SAMPLES[@]}"
printf '  %s\n' "${SAMPLES[@]}"
echo "Threads: $THREADS | SPAdes memory: ${MEM} GB | minimum contig: ${MIN_CONTIG} bp"

# ---------- per-sample steps ----------
step() {
    local name=$1 fn=$2
    if [[ -f $S/.done/$name ]]; then
        echo "  [skip] $name"
        return
    fi
    echo "  [run ] $name  $(date +%H:%M:%S)"
    "$fn" >"$S/logs/$name.log" 2>&1
    touch "$S/.done/$name"
}

do_trim() {
    mkdir -p "$S/1_reads"
    local r1 r2 f
    mapfile -t r1 <<<"$R1"
    mapfile -t r2 <<<"$R2"
    for f in "${r1[@]}" "${r2[@]}"; do
        gzip -t "$f" || { echo "damaged or incomplete file: $f"; return 1; }
    done
    if (( ${#r1[@]} > 1 )); then
        echo "merging ${#r1[@]} lanes"
        cat "${r1[@]}" >"$S/1_reads/R1.merged.fastq.gz"
        cat "${r2[@]}" >"$S/1_reads/R2.merged.fastq.gz"
        r1=("$S/1_reads/R1.merged.fastq.gz")
        r2=("$S/1_reads/R2.merged.fastq.gz")
    fi
    core fastp -i "${r1[0]}" -I "${r2[0]}" \
        -o "$S/1_reads/R1.trim.fastq.gz" -O "$S/1_reads/R2.trim.fastq.gz" \
        --detect_adapter_for_pe --cut_tail --cut_tail_mean_quality 20 \
        -q 20 -l 50 -w "$(( THREADS > 16 ? 16 : THREADS ))" \
        -j "$S/1_reads/fastp.json" -h "$S/1_reads/fastp.html"
    rm -f "$S/1_reads/R1.merged.fastq.gz" "$S/1_reads/R2.merged.fastq.gz"
}

do_assembly() {
    rm -rf "$S/2_assembly"
    mkdir -p "$S/2_assembly"
    core spades.py --isolate -1 "$S/1_reads/R1.trim.fastq.gz" -2 "$S/1_reads/R2.trim.fastq.gz" \
        -t "$THREADS" -m "$MEM" -o "$S/2_assembly/spades"
    core seqkit seq -m "$MIN_CONTIG" "$S/2_assembly/spades/contigs.fasta" |
        core seqkit replace -p '.+' -r 'contig_{nr}' --nr-width 4 >"$CONTIGS"
    [[ -s $CONTIGS ]] || { echo "no contig of at least $MIN_CONTIG bp"; return 1; }
}

do_quast() {
    core quast.py "$CONTIGS" --min-contig "$MIN_CONTIG" --threads "$THREADS" -o "$S/3_quality/quast"
}

do_coverage() {
    mkdir -p "$S/3_quality"
    core minimap2 -ax sr -t "$THREADS" "$CONTIGS" \
        "$S/1_reads/R1.trim.fastq.gz" "$S/1_reads/R2.trim.fastq.gz" |
        core samtools sort -@ 2 -o "$S/3_quality/mapped.bam" -
    core samtools index "$S/3_quality/mapped.bam"
    core samtools coverage "$S/3_quality/mapped.bam" >"$S/3_quality/coverage.tsv"
    core samtools flagstat "$S/3_quality/mapped.bam" >"$S/3_quality/flagstat.txt"
}

do_checkm() {
    local low=()
    (( MEM < 20 )) && low=(--lowmem)
    checkm checkm2 predict --input "$CONTIGS" --output-directory "$S/3_quality/checkm2" \
        --database_path "$CHECKM_DB" --threads "$THREADS" --force ${low[@]+"${low[@]}"}
}

do_annotation() {
    annot bakta --db "$BAKTA_DB" --output "$S/4_annotation" --prefix "$SAMPLE" \
        --threads "$THREADS" --force --skip-plot "$CONTIGS"
}

do_rrna() {
    mkdir -p "$S/5_identification"
    core barrnap --kingdom bac --threads "$THREADS" --outseq "$S/5_identification/rRNA.fasta" \
        "$CONTIGS" >"$S/5_identification/rRNA.gff"
    core seqkit grep -r -p '^16S_rRNA' "$S/5_identification/rRNA.fasta" \
        >"$S/5_identification/16S.fasta"
}

do_screen() {
    mkdir -p "$S/6_screening"
    local db
    for db in card vfdb plasmidfinder; do
        screen abricate --db "$db" --threads "$THREADS" "$CONTIGS" >"$S/6_screening/$db.tsv"
    done
    screen mlst "$CONTIGS" >"$S/6_screening/mlst.tsv"
}

do_pgpr() {
    mkdir -p "$S/6_screening"
    core python3 "$SCRIPT_DIR/scripts/pgpr_screen.py" \
        "$S/4_annotation/$SAMPLE.tsv" "$S/6_screening/pgpr_candidates.tsv"
}

process_sample() {
    S="$OUTPUT/$SAMPLE"
    CONTIGS="$S/2_assembly/$SAMPLE.fasta"
    mkdir -p "$S/logs" "$S/.done"
    step trim       do_trim
    step assembly   do_assembly
    step quast      do_quast
    step coverage   do_coverage
    if (( RUN_CHECKM )); then step checkm2 do_checkm; fi
    step annotation do_annotation
    step rrna       do_rrna
    step screening  do_screen
    step pgpr       do_pgpr
}

FAILED=()
for SAMPLE in "${SAMPLES[@]}"; do
    echo
    echo "=== $SAMPLE ==="
    R1=${R1S[$SAMPLE]}
    R2=${R2S[$SAMPLE]}
    # the subshell keeps "stop on first error" active while other samples continue
    set +e
    ( set -e; process_sample )
    status=$?
    set -e
    if (( status != 0 )); then
        echo "  FAILED - see the newest file in $OUTPUT/$SAMPLE/logs/"
        FAILED+=("$SAMPLE")
    fi
done

echo
[[ -n $ONLY_SAMPLE ]] || write_report
if (( ${#FAILED[@]} > 0 )); then
    echo "Failed samples: ${FAILED[*]}"
    exit 1
fi
echo "All samples finished."
