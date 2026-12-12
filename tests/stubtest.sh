#!/usr/bin/env bash
# Offline logic test: every bioinformatics tool and sbatch is replaced by a fake.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T=$(mktemp -d)
mkdir -p "$T/bin" "$T/reads/sub" "$T/db/bakta/db"
echo "{}" >"$T/db/bakta/db/version.json"
export PY
PY=$(command -v python)

stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$T/bin/$1"; chmod +x "$T/bin/$1"; }
arg='arg(){ local k=$1; shift; while (($#)); do [[ $1 == "$k" ]] && { echo "$2"; return; }; shift; done; }'
stub python3 '"$PY" "$@"'
stub fastp "$arg"'
: >"$(arg -o "$@")"; : >"$(arg -O "$@")"; : >"$(arg -h "$@")"
echo "{\"summary\":{\"before_filtering\":{\"total_reads\":100},\"after_filtering\":{\"total_reads\":90,\"q30_rate\":0.95}}}" >"$(arg -j "$@")"'
stub spades.py "$arg"'
o=$(arg -o "$@"); mkdir -p "$o"; printf ">n\nACGT\n" >"$o/contigs.fasta"'
stub seqkit 'case $1 in seq) cat "${@: -1}";; replace) cat;; grep) cat "${@: -1}";; esac'
stub quast.py "$arg"'
o=$(arg -o "$@"); mkdir -p "$o"; printf "# contigs\t1\nTotal length\t4\nN50\t4\n" >"$o/report.tsv"'
stub minimap2 'echo sam'
stub samtools "$arg"'
case $1 in sort) cat >"$(arg -o "$@")";; coverage) printf "#rname\tstartpos\tendpos\tmeandepth\ncontig_0001\t1\t4\t50\n";; esac'
stub checkm2 "$arg"'
[[ $1 == predict ]] || exit 0; o=$(arg --output-directory "$@"); mkdir -p "$o"; printf "Name\tCompleteness\tContamination\nx\t99.0\t7.0\n" >"$o/quality_report.tsv"'
stub bakta "$arg"'
o=$(arg --output "$@"); p=$(arg --prefix "$@"); mkdir -p "$o"
printf "Annotation:\ntRNAs: 2\nrRNAs: 1\nCDSs: 3\n" >"$o/$p.txt"
printf "#Annotated with Bakta\n#Sequence Id\tType\tStart\tStop\tStrand\tLocus Tag\tGene\tProduct\tDbXrefs\nc1\tcds\t1\t9\t+\tL1\tacdS\tdeaminase\t\n" >"$o/$p.tsv"'
stub bakta_db 'echo "SHOULD_NOT_RUN: bakta_db" >&2'
stub barrnap "$arg"'
[[ $(arg --outseq "$@") ]] && printf ">16S_rRNA::c:1-4(+)\nACGT\n" >"$(arg --outseq "$@")"; true'
stub abricate '[[ $1 == --list ]] && printf "DATABASE\tSEQUENCES\ncard\t10\nvfdb\t10\n" && exit; printf "#FILE\tGENE\n"'
stub abricate-get_db 'echo SHOULD_NOT_RUN'
stub mlst 'printf "f\t-\t-\n"'
stub sbatch 'echo "SBATCH $*" >>"$SBLOG"; echo 123'
stub curl 'echo "NETWORK CALL ATTEMPTED" >&2; exit 1'

for f in A_S1_L001_R1_001 A_S1_L001_R2_001 A_S1_L002_R1_001 A_S1_L002_R2_001 sub/B_1 sub/B_2; do
    echo x | gzip >"$T/reads/$f.fastq.gz"
done
export BWGS_LOCAL_CONFIG=/nonexistent NO_EXISTING_TOOLS=1 PATH="$T/bin:$PATH" DB_DIR="$T/db" MM="$T/none" CHECKM2_DB="" CHECKM2DB="" SBLOG="$T/sbatch.log"

echo "##### setup check (missing CheckM2 db and plasmidfinder; must not download)"
bash $REPO/setup.sh --check-only; echo "exit=$?"
echo "##### setup interactive, answer no"
printf 'n\nn\n' | bash $REPO/setup.sh; echo "exit=$?"
echo "##### run refuses without database"
bash $REPO/run_pipeline.sh -i "$T/reads" -o "$T/out0"; echo "exit=$?"
echo db >"$T/db/x.dmnd"
stub abricate '[[ $1 == --list ]] && printf "DATABASE\tSEQUENCES\ncard\t10\nvfdb\t10\nplasmidfinder\t10\n" && exit; printf "#FILE\tGENE\n"'
echo "##### full run"
bash $REPO/run_pipeline.sh -i "$T/reads" -o "$T/out" -t 2 -m 8; echo "exit=$?"
cat "$T/out/summary.tsv"
head -n 8 "$T/out/software_versions.txt"
echo "##### resume"
bash $REPO/run_pipeline.sh -i "$T/reads" -o "$T/out" -t 2 -m 32 | grep -c skip
echo "##### skip checkm2, single sample"
bash $REPO/run_pipeline.sh -i "$T/reads" -o "$T/out2" -s -n B; echo "exit=$?"; ls "$T/out2"
echo "##### slurm submit"
echo y | bash $REPO/submit_slurm.sh -i "$T/reads" -o "$T/out3"; echo "exit=$?"
cat "$SBLOG"
echo "##### run the wrapped command of array task 2"
wrap=$(sed -n '1s/.*--wrap=//p' "$SBLOG")
SLURM_ARRAY_TASK_ID=2 bash -c "$wrap" | tail -n 4
rm -rf "$T"
