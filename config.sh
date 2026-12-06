# Settings. Edit this file once on your HPC account.

# ---- where tools and databases live (use project/scratch space if HOME is small) ----
DB_DIR="${DB_DIR:-$HOME/databases}"
MAMBA_ROOT_PREFIX="${MAMBA_ROOT_PREFIX:-$HOME/micromamba}"
MM="${MM:-$HOME/.local/bin/micromamba}"

# Full path to an existing CheckM2 database file (*.dmnd), if your cluster already has one.
CHECKM2_DB="${CHECKM2_DB:-}"

# Environment modules to load if your cluster already provides the tools, e.g.
# MODULES="fastp spades/4.0.0 quast samtools"   (check names with: module avail)
MODULES="${MODULES:-}"

# ---- Slurm (used by submit_slurm.sh) ----
ACCOUNT=""            # leave empty if your cluster does not need it
PARTITION=""          # leave empty for the default partition
CPUS=16               # per sample
MEM_GB=32             # per sample
TIME="12:00:00"       # per sample
MAX_PARALLEL=4        # samples running at the same time
EMAIL=""              # leave empty for no e-mail
