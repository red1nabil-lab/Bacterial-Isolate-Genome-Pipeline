#!/usr/bin/env bash
# Check tools and databases; offer to install or download only what is missing.
# Run on a login node (compute nodes often have no internet access).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib.sh"

MODE=ask
SKIP_CHECKM=0
usage() {
    cat <<EOF
Usage: bash setup.sh [option]
  (no option)     check, then ask before every installation or download
  --check-only    only report what is present and what is missing
  --yes           install and download everything missing without asking
  --no-checkm     ignore CheckM2 and its database (run the pipeline with -s)
EOF
}
for arg in "$@"; do
    case $arg in
        --check-only) MODE=check ;;
        --yes) MODE=yes ;;
        --no-checkm) SKIP_CHECKM=1 ;;
        -h|--help) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
done

load_settings

confirm() {
    case $MODE in
        check) return 1 ;;
        yes) return 0 ;;
    esac
    local answer=""
    read -r -p "    $1 [y/N]: " answer || true
    [[ $answer == [yY] || $answer == [yY][eE][sS] ]]
}

install_micromamba() {
    [[ -x $MM ]] && return 0
    mkdir -p "$(dirname "$MM")"
    curl -fL --retry 3 -o "$MM.part" \
        https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-linux-64
    chmod +x "$MM.part"
    mv "$MM.part" "$MM"
}

install_env() {
    local env=$1
    install_micromamba
    # shellcheck disable=SC2086
    "$MM" create -y -p "$MAMBA_ROOT_PREFIX/envs/$env" --override-channels --strict-channel-priority \
        -c conda-forge -c bioconda ${ENV_PACKAGES[$env]}
    touch "$MAMBA_ROOT_PREFIX/envs/$env/.complete"
}

PROBLEMS=0
problem() { PROBLEMS=$((PROBLEMS + 1)); }

echo "== 1. Tools =="
for env in "${ENVS[@]}"; do
    (( SKIP_CHECKM )) && [[ $env == bwgs-checkm ]] && continue
    missing=$(missing_tools "$env")
    if [[ -z $missing ]]; then
        echo "  OK       ${ENV_TOOLS[$env]}"
        continue
    fi
    echo "  MISSING  $missing"
    if confirm "Install environment $env (${ENV_PACKAGES[$env]})?"; then
        install_env "$env"
    else
        problem
    fi
done

echo
echo "== 2. Databases =="

# CheckM2 (large download, about 3 GB)
if (( ! SKIP_CHECKM )); then
    db=$(find_checkm_db)
    if [[ -n $db ]]; then
        echo "  OK       CheckM2: $db"
    else
        echo "  MISSING  CheckM2 database (searched CHECKM2_DB, \$CHECKM2DB and $DB_DIR)"
        if ! have bwgs-checkm checkm2; then
            echo "           install the checkm2 tool first"
            problem
        elif confirm "Download it (about 3 GB) into $DB_DIR/checkm2?"; then
            mkdir -p "$DB_DIR/checkm2"
            checkm checkm2 database --download --path "$DB_DIR/checkm2"
            [[ -n $(find_checkm_db) ]] || die "download finished but no .dmnd file was found"
        else
            problem
        fi
    fi
fi

# ABRicate databases (normally shipped with the tool)
if have bwgs-screen abricate; then
    list=$(screen abricate --list 2>/dev/null || true)
    for name in card vfdb plasmidfinder; do
        if awk -v n="$name" '$1 == n && $2 > 0 {found=1} END {exit !found}' <<<"$list"; then
            echo "  OK       ABRicate: $name"
        else
            echo "  MISSING  ABRicate: $name"
            if confirm "Download the $name database?"; then
                screen abricate-get_db --db "$name" --force
            else
                problem
            fi
        fi
    done
else
    echo "  ?        ABRicate databases: cannot check until abricate is installed"
    problem
fi

# Bakta database (large download: about 30 GB for the full database, 1.5 GB for the light one)
if have bwgs-bakta bakta; then
    if [[ -s $BAKTA_DB/version.json ]]; then
        echo "  OK       Bakta database: $BAKTA_DB"
    else
        echo "  MISSING  Bakta database ($BAKTA_DB)"
        if confirm "Download the full Bakta database (about 30 GB) into $(dirname "$BAKTA_DB")?"; then
            mkdir -p "$(dirname "$BAKTA_DB")"
            annot bakta_db download --output "$(dirname "$BAKTA_DB")" --type full
            [[ -s $BAKTA_DB/version.json ]] || die "download finished but $BAKTA_DB/version.json is missing"
        else
            problem
        fi
    fi
else
    echo "  ?        Bakta database: cannot check until bakta is installed"
    problem
fi

echo
if (( PROBLEMS == 0 )); then
    echo "Everything is ready."
else
    echo "$PROBLEMS item(s) still missing. Run 'bash setup.sh' again to install or download them."
    exit 1
fi
