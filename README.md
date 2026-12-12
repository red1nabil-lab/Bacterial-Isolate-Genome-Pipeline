# Bacterial Isolate Genome Pipeline

**From Illumina reads to assembled, quality-checked and annotated genomes of soil and root
bacteria. Runs on HPC (Slurm) or Linux.**

Paired-end **Illumina** reads from **pure cultures** (for example soil and root isolates)
to assembly, quality control, annotation and first-pass screening, on an HPC cluster with
Slurm or on any Linux computer.

Not suitable for Nanopore/PacBio reads, metagenomes or mixed cultures.

> **Status: not yet tested with the real tools.** The script logic was checked with
> stand-in programs only. Test it on one isolate and check every output before using results.

## 1. Set up on your HPC account (once)

Log in to the cluster, then get the code:

```bash
git clone https://github.com/red1nabil-lab/Bacterial-Isolate-Genome-Pipeline.git
cd Bacterial-Isolate-Genome-Pipeline
nano config.sh                  # storage folders, modules, Slurm account and resources
bash setup.sh --check-only      # report what exists and what is missing; downloads nothing
bash setup.sh                   # asks y/N before each installation or download
```

| Command | Behaviour |
|---|---|
| `bash setup.sh --check-only` | only checks |
| `bash setup.sh` | asks before each missing item |
| `bash setup.sh --yes` | gets everything missing without asking |
| add `--no-checkm` | ignores CheckM2 and its database |

Choices in `config.sh`:

- **Your cluster already has the tools:** list them in `MODULES`. Module names differ
  between clusters (`module avail`).
- **Your cluster already has the CheckM2 database:** set `CHECKM2_DB` to the `.dmnd` file,
  and nothing is downloaded.
- **Your cluster already has a Bakta database:** set `BAKTA_DB` to the folder that contains
  `version.json`. `setup.sh` otherwise downloads the full database (about 30 GB to download,
  roughly 70 GB on disk, from Zenodo; this can take hours). The light database
  (`bakta_db download --type light`, about 1.5 GB) is much smaller but names fewer genes.
- **Settings that only apply to your cluster** (paths of tools that are already installed in
  `TOOL_ENV`, the Slurm account) go into `config.local.sh`, which is read at the end of
  `config.sh` and is not uploaded to GitHub.
- **Small home quota:** point `DB_DIR` and `MAMBA_ROOT_PREFIX` to project or scratch space.
  Allow roughly 100 GB with the full Bakta database. Scratch space may be purged automatically.

Run setup on a **login node**; compute nodes often have no internet access.
Check your cluster's rules on installing software and using login nodes.

## 2. Prepare your reads

Put all read pairs in one folder. Accepted names:

```
Isolate01_S1_L001_R1_001.fastq.gz   Isolate01_S1_L001_R2_001.fastq.gz
Isolate02_R1.fastq.gz               Isolate02_R2.fastq.gz
Isolate03_1.fq.gz                   Isolate03_2.fq.gz
```

If one isolate was sequenced on several lanes (`_L001`, `_L002`, ...), keep the files as they
are: the pipeline merges the lanes before trimming and removes the merged copy afterwards.
Each input file is tested with `gzip -t` first, so an incomplete copy stops that sample.

## 3. Run

On an HPC with Slurm (one job per sample, then a summary job):

```bash
bash submit_slurm.sh -i /path/to/reads -o /path/to/results
```

It checks tools and databases, lists the samples and asks before submitting.
Add `-s` to skip CheckM2, or `-c 1000` to change the minimum contig length.
Job logs are in `results/slurm_logs/`.

Without Slurm, or inside an interactive job:

```bash
bash run_pipeline.sh -i /path/to/reads -o /path/to/results -t 16 -m 28
```

| Option | Meaning |
|---|---|
| `-t 16` | number of threads |
| `-m 28` | SPAdes memory limit (GB) |
| `-c 500` | minimum contig length (bp) |
| `-s` | skip CheckM2 |
| `-r` | only rebuild the summary table |

If a run stops, repeat the same command: finished steps are skipped.
If you change reads or settings, use a new results folder.

## 4. Steps

| Step | Tool | Output folder |
|---|---|---|
| Adapter and quality trimming | fastp | `1_reads` (open `fastp.html`) |
| Assembly | SPAdes `--isolate` | `2_assembly` |
| Assembly statistics | QUAST | `3_quality/quast` |
| Read mapping and depth | minimap2, SAMtools | `3_quality` |
| Completeness and contamination | CheckM2 | `3_quality/checkm2` |
| Annotation | Bakta | `4_annotation` |
| rRNA / 16S extraction | barrnap | `5_identification` |
| Resistance, virulence, plasmid replicons, MLST | ABRicate (CARD, VFDB, PlasmidFinder), mlst | `6_screening` |
| Plant growth-promotion candidates | keyword search of the annotation | `6_screening/pgpr_candidates.tsv` |

`summary.tsv` (opens in Excel) collects all samples. `software_versions.txt` records the
installed versions.

## 5. Reading the results

| Warning | Meaning |
|---|---|
| `LOW_DEPTH` | mean depth below 30x |
| `LOW_COMPLETENESS` | CheckM2 completeness below 90 % |
| `CONTAMINATION` | CheckM2 contamination above 5 %: re-streak and re-sequence |
| `INCOMPLETE_RUN` | a step failed or was skipped by error; see `logs/` |

These thresholds are common screening values, not a guarantee of quality.

Interpret screening results with care:

- ABRicate's plasmid and virulence databases are biased towards clinical bacteria;
  "none" does not prove absence in environmental isolates.
- PGPR hits are candidate genes found by name. Confirm them by sequence comparison and
  laboratory assays before reporting a trait.

## 6. Follow-up on the web

- **Species identification:** upload `2_assembly/<sample>.fasta` to TYGS
  (https://tygs.dsmz.de). A 16S match alone often cannot separate species.
- **Biosynthetic gene clusters:** upload `4_annotation/<sample>.gbff` to antiSMASH
  (https://antismash.secondarymetabolites.org).

## 7. Citing

Cite every tool you report, with the version from `software_versions.txt`: fastp, SPAdes,
SeqKit, QUAST, minimap2, SAMtools, CheckM2, Bakta (and its database version), barrnap, ABRicate (and the databases
used), mlst (PubMLST).

## Offline logic test

`bash tests/stubtest.sh` runs the scripts with stand-in tools and a fake `sbatch`; nothing is
downloaded or submitted. Read its output: it does not report a single pass/fail result,
and it does not test the real bioinformatics tools.
