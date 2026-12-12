# Functions shared by setup.sh, run_pipeline.sh and submit_slurm.sh (sourced, not run).

die() { echo "ERROR: $*" >&2; exit 1; }

load_settings() {
    local config="${BWGS_CONFIG:-$SCRIPT_DIR/config.sh}"
    [[ -f $config ]] || die "settings file not found: $config"
    # shellcheck disable=SC1090
    source "$config"
    export MAMBA_ROOT_PREFIX
    if [[ -n $MODULES ]]; then
        type module >/dev/null 2>&1 || die "MODULES is set but the 'module' command is not available"
        set +u
        # shellcheck disable=SC2086
        module load $MODULES || die "could not load modules: $MODULES"
        set -u
    fi
}

has_env() { [[ -x $MM && -f $MAMBA_ROOT_PREFIX/envs/$1/.complete ]]; }

# Run a command inside our environment if it exists, otherwise from PATH / modules.
existing() { local d=${TOOL_ENV[$1]:-}; [[ -n $d && -x $d/bin/$1 ]]; }

tool() {
    local env=$1
    shift
    if existing "$1"; then
        # each tool sees its own environment first (its perl, python, blast, ...)
        local d=${TOOL_ENV[$1]}
        PATH="${SHIM_DIR:+$SHIM_DIR:}$d/bin:$PATH" "$d/bin/$1" "${@:2}"
    elif has_env "$env"; then
        "$MM" run -p "$MAMBA_ROOT_PREFIX/envs/$env" "$@"
    else
        "$@"
    fi
}
core()   { tool bwgs-core "$@"; }
annot()  { tool bwgs-bakta "$@"; }
screen() { tool bwgs-screen "$@"; }
checkm() { tool bwgs-checkm "$@"; }

have() { existing "$2" || tool "$1" bash -c 'command -v "$1" >/dev/null' _ "$2" 2>/dev/null; }

ENVS=(bwgs-core bwgs-bakta bwgs-screen bwgs-checkm)
declare -A ENV_TOOLS=(
    [bwgs-core]="python3 fastp spades.py seqkit quast.py minimap2 samtools barrnap"
    [bwgs-bakta]="bakta"
    [bwgs-screen]="abricate mlst"
    [bwgs-checkm]="checkm2"
)
declare -A ENV_PACKAGES=(
    [bwgs-core]="python=3.10 fastp spades seqkit quast minimap2 samtools barrnap"
    [bwgs-bakta]="bakta"
    [bwgs-screen]="abricate mlst"
    [bwgs-checkm]="checkm2"
)

missing_tools() {
    local env=$1 t out=()
    for t in ${ENV_TOOLS[$env]}; do
        have "$env" "$t" || out+=("$t")
    done
    echo "${out[*]-}"
}

find_checkm_db() {
    local f
    for f in "$CHECKM2_DB" "${CHECKM2DB:-}"; do
        if [[ -n $f && -s $f ]]; then
            echo "$f"
            return
        fi
    done
    if [[ -d $DB_DIR ]]; then
        find "$DB_DIR" -type f -name '*.dmnd' -size +0 2>/dev/null | head -n 1
    fi
}
