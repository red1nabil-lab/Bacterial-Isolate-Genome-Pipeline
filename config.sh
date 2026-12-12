# Settings. Edit this file once on your HPC account.
# Settings that only apply to your own cluster (paths of tools that are already installed,
# Slurm account) can go into config.local.sh next to this file; it is read at the end of this
# file, overrides everything here and is not uploaded to GitHub.

# ---- where tools and databases live (use project/scratch space if HOME is small) ----
DB_DIR="${DB_DIR:-$HOME/databases}"
MAMBA_ROOT_PREFIX="${MAMBA_ROOT_PREFIX:-$HOME/micromamba}"
MM="${MM:-$HOME/.local/bin/micromamba}"

# Tools that are already installed: tool name -> environment folder that provides it, e.g.
#   TOOL_ENV[fastp]=$HOME/.conda/envs/qc      (put such lines in config.local.sh)
# A tool that is not listed is looked up in our own environments, then on PATH / modules.
declare -gA TOOL_ENV=()
SHIM_DIR=""

# Full path to an existing CheckM2 database file (*.dmnd), if your cluster already has one.
CHECKM2_DB="${CHECKM2_DB:-}"

# Bakta database folder (the one that contains version.json). Download it with setup.sh.
BAKTA_DB="${BAKTA_DB:-$DB_DIR/bakta/db}"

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

# ---- your own cluster settings (not uploaded) ----
_local="${BWGS_LOCAL_CONFIG:-${BASH_SOURCE[0]%/*}/config.local.sh}"
# shellcheck disable=SC1090
[[ -f $_local ]] && source "$_local"
unset _local
