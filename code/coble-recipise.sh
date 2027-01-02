#!/usr/bin/env bash
##############
# Generate the sh script from the recipe
##############
# Inputs ----
# 1. --recipe yamlfile
# 2. --env environment name or path
# 3. --output recipe file
# 4. --outdir output log files directory
# Outputs ----
# --stdout --
# 1. success=Y/N
# 2. recipefile path
# --filesystem --
# 1. recipe file
# 2. log files in outdir
###############

# Default values
ENV_INPUT="coble"
ENV_SET_BY_USER=false
YAML_FILE=""
RECIPE_FILE=""
ENV_NAME=""
OUTDIR="."
CONDA_ALIAS="conda"
CONDA_EXE="conda"
VAL_FILE=""
VAL_FOLDER=""
VALIDATED=false
#CRAN_REPO="https://cloud.r-project.org/"
CRAN_REPO="https://packagemanager.posit.co/cran/latest"
HAS_REMOTES=False
HAS_BIOCMANAGER=False
SOLVER="libmamba"

echo "[coble-recipise] Starting recipise process..." >&2

# NOW deactivate
MAX_DEACTIVATIONS=5
count=0
comment_gather=""
R_INSTALLED=false

remove_trailing_backslash() {
    local file="$1"
    local tmp

    tmp="$(mktemp)" || return 1
    sed '$ s/\\$//' "$file" > "$tmp" || { rm -f "$tmp"; return 1; }

    cp "$file" "$file.bak" || { rm -f "$tmp"; return 1; }
    mv "$tmp" "$file"

    if [[ -n "$comment_gather" ]]; then
        printf '%s' "$comment_gather" >> "$file"
        comment_gather=""
    fi
}

# The end of a line can have the sha256 of a conda package, conda wants it as name=version=build[sha256=...]
sha_pattern='[[:space:]]+sha256=([0-9a-f]{64})[[:space:]]*$'
split_sha256() {
    entry_only="$1"
    entry_sha=""
    if [[ "$1" =~ $sha_pattern ]]; then
        entry_sha="[sha256=${BASH_REMATCH[1]}]"
        entry_only="${1%%[[:space:]]*sha256=*}"
    elif [[ "$1" == *[[:space:]]sha256=* ]]; then
        echo "[coble-recipise] The sha256 of '${1%%[[:space:]]*sha256=*}' is not 64 numbers and letters a-f at the end of the line - please fix the recipe file and then resume" >&2
        echo "N"
        exit 1
    fi
}

# Parse named arguments
show_help() {
    echo "----- coble recipise help ----------"
    echo "Usage: $0 [--env ENV] [--recipe CBL] [--output RECIPE] [--outdir OUTDIR]"
    echo "  --env      ENV     Specify conda environment name or prefix (optional)"
    echo "  --recipe   CBL     Specify input CBL file (optional, default: ./coble-capture.cbl)"
    echo "  --output   RECIPE  Specify output recipe file (optional, default: ./coble-reciped-reproduce.sh)"
    echo "  --alias    EXE     Specify optional alternative to conda eg mamba"
    echo "  --validate FILE    Specify optional validation file"
    echo "  --val-folder FILEs  Specify additionals validation files"
    echo "  -h, --help         Show this help message and exit"
}

while [[ $# -gt 0 ]]; do
    key="$1"
    case $key in
        --env)
            ENV_INPUT="$2"
            ENV_SET_BY_USER=true
            shift; shift
            ;;
        --recipe)
            YAML_FILE="$2"
            shift; shift
            ;;
        --output)
            RECIPE_FILE="$2"
            shift; shift
            ;;
        --alias)
            CONDA_ALIAS="$2"
            shift; shift
            ;;
        --outdir)
            OUTDIR="$2"
            shift; shift
            ;;
        --validate)
            VAL_FILE="$2"
            shift; shift
            ;;
        --val-folder)
            VAL_FOLDER="$2"
            shift; shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            shift
            ;;
    esac
done

# a non-breaking space, often pasted in from a web page, is read as a normal space
NBSP=$'\xc2\xa0'

# If --env wasn't given explicitly, look for a "coble: - environment: NAME" entry
# in the recipe itself and use that as the environment name instead of the default.
if [[ "$ENV_SET_BY_USER" == false && -n "$YAML_FILE" && -f "$YAML_FILE" ]]; then
    scan_section=""
    while IFS= read -r scan_line; do
        scan_line="$(echo -e "${scan_line//$NBSP/ }" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        if [[ "$scan_line" == "coble:"* ]]; then
            scan_section="coble"
        elif [[ "$scan_line" =~ ^([a-zA-Z0-9_-]+):$ ]]; then
            scan_section=""
        elif [[ "$scan_section" == "coble" && "$scan_line" == "-"* ]]; then
            scan_entry="${scan_line#- }"
            if [[ "$scan_entry" == "environment:"* ]]; then
                coble_env_name="$(echo "${scan_entry#environment:}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
                if [[ -n "$coble_env_name" ]]; then
                    echo "[coble-recipise] Using environment name '$coble_env_name' from recipe's coble: section" >&2
                    ENV_INPUT="$coble_env_name"
                fi
            fi
        fi
    done < "$YAML_FILE"
fi

# Set CONDA_ENV: blank if ENV_INPUT is empty, otherwise --name or --prefix
if [[ -z "$ENV_INPUT" ]]; then
    CONDA_ENV=""
elif [[ "$ENV_INPUT" == */* ]]; then
    CONDA_ENV="--prefix $ENV_INPUT"
    # take of the last / for the name
    ENV_NAME="${ENV_INPUT##*/}"
else
    CONDA_ENV="--name $ENV_INPUT"
    ENV_NAME="$ENV_INPUT"
fi

if [[ -z "$YAML_FILE" ]]; then
    # if an env-name was entered, use that for the recipe file name
    YAML_FILE="./coble-captured-$ENV_NAME.yml"
fi

if [[ -z "$YAML_FILE" || ! -f "$YAML_FILE" ]]; then
    echo "Error: CBL file not found: $YAML_FILE" >&2
    echo "N"
    exit 1
fi

# a recipe can be read as empty if it is still being saved, often on a shared drive
if ! grep -avE '^[[:space:]]*(#|$)|^[[:space:]]*[a-zA-Z0-9_-]+:[[:space:]]*(#.*)?$' "$YAML_FILE" | tr -d '\0' | grep -aq '[^[:space:]]'; then
    echo "[coble-recipise] $YAML_FILE is empty or has no packages in it - has it finished saving? Nothing has been installed or deleted, check the file and then resume" >&2
    echo "N"
    exit 1
fi

# Set RECIPE_FILE if not provided, and prepend OUTDIR
mkdir -p "$OUTDIR"
if [[ -z "$RECIPE_FILE" ]]; then
    base_name="${YAML_FILE##*/}"
    base_name_noext="${base_name%.*}"
    RESULTS_DIR="$(dirname "$YAML_FILE")"
    RECIPE_FILE="$RESULTS_DIR/${base_name_noext}.sh"
fi
# if recipe file already exists copy it
if [[ -f "$RECIPE_FILE" ]]; then
    cp "$RECIPE_FILE" "$RECIPE_FILE".bak
    echo "[coble-recipise] Existing recipe file backed up to: $RECIPE_FILE.bak" >&2
fi
: > "$RECIPE_FILE"

# Now show all the inputs
echo "[coble-recipise] Using inputs:" >&2
echo "  ENV_INPUT: $ENV_INPUT" >&2
echo "  CBL_FILE: $YAML_FILE" >&2
echo "  RECIPE_FILE: $RECIPE_FILE" >&2

UPDATE_CONDA="--no-update-deps"
UPDATE_R="default"
#UPDATE_BIOC="TRUE"
NCPUS="1"
DEPS_CONDA="--no-update-deps"
# for the conda sections, only set by dependencies: false
NO_DEPS_CONDA=""
DEPS_PYTHON=""
DEPS_R="NA"
PRIORITY="strict"
R_HELPERS=true

# output is a recipe file for conda env create (always in current directory)
echo "[coble-recipise] Recipising conda environment from coble yaml file $YAML_FILE" >&2
echo "[coble-recipise] Recipising conda environment to recipe file $RECIPE_FILE" >&2
echo "[coble-recipise] Using conda executable $CONDA_EXE: $(which $CONDA_EXE)" >&2
echo "[coble-recipise] Using conda alias $CONDA_ALIAS: $(which $CONDA_ALIAS)" >&2

# Clear the aggregate file at the start
{
	echo "#!/usr/bin/env bash"
    echo ""
    echo "#####################################################"
    echo -e "# COBLE:recipe, (c) ICR 2026"
    CAPTURE_DATE=$(date '+%Y-%m-%d')
	CAPTURE_TIME=$(date '+%H:%M:%S %Z')
	CAPTURE_USER=$(whoami)
	echo -e "# Capture date: $CAPTURE_DATE"
	echo -e "# Capture time: $CAPTURE_TIME"
	echo -e "# Captured by: $CAPTURE_USER"
    echo -e "# Captured on: $(hostname)"
    echo "#####################################################"
    echo -e "# source bashrc for conda"
    #echo -e "source \"\$(conda info --base)/etc/profile.d/conda.sh\""
    #echo 'eval "$('"$CONDA_ALIAS"' shell hook --shell=bash)"'
    #echo -e "source ~/.bashrc"

    # Initialize conda - try .bashrc first, fall back to conda init

    #echo -e "if [ -f ~/.bashrc ]; then source ~/.bashrc; else if command -v conda &> /dev/null; then eval \"\$(conda shell.bash hook)\"; fi; fi"
    echo -e "if [ -f ~/.bash_profile ]; then source ~/.bash_profile; elif [ -f ~/.bashrc ]; then source ~/.bashrc; elif command -v conda > /dev/null 2>&1; then eval \"\$(conda shell.bash hook)\"; fi"

    echo "# Using conda executable $CONDA_EXE: $(which $CONDA_EXE)"
    echo "# Using conda alias $CONDA_ALIAS: $(which $CONDA_ALIAS)"
    echo "#####################################################"
    echo ""
} > "$RECIPE_FILE"

### 01 Language checking checking ########################################
languages_line="${CONDA_EXE} env remove ${CONDA_ENV} -y 2>/dev/null || true"
languages_line+="\n${CONDA_EXE} create --no-default-packages ${CONDA_ENV} -y"

CURRENT_SECTION="bash"
r_count=0
python_count=0
lang_extra=""
lang_alone=""
lang_specs=""
lang_channels=""
while IFS= read -r line; do
    # Trim leading/trailing whitespace
    line="$(echo -e "${line//$NBSP/ }" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    if [[ "$line" == "languages:"* ]]; then
        CURRENT_SECTION="languages"
    elif [[ "$line" == "channels:"* ]]; then
        CURRENT_SECTION="channels"
    elif [[ -z "$line" || "$line" == \#* ]]; then
        continue
    elif [[ "$line" != "-"* ]]; then
        CURRENT_SECTION=""
    elif [[ "$CURRENT_SECTION" == "languages" && "$line" == "-"* ]]; then
        entry="$(echo "${line#-}" | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        split_sha256 "$entry"
        entry="$entry_only"
        if [[ "$entry" =~ [a-zA-Z0-9][[:space:]]+[a-zA-Z0-9] ]]; then
            echo "[coble-recipise] '$entry' in languages: has a space in it, a version needs an = eg python=3.14 - please fix the recipe file and then resume" >&2
            echo "N"
            exit 1
        fi
        entry="${entry//[[:space:]]/}"
        lang_pkg="${entry%%[=@<>]*}"
        lang_src=""
        if [[ "$entry" == *@* ]]; then
            lang_src="${entry#*@}"
        fi
        if [[ -z "$entry" || "$entry" == *"no-deps"* ]]; then
            continue
        elif [[ "$lang_pkg" == "r-base" ]]; then
            r_count=$((r_count + 1))
        elif [[ "$lang_pkg" == "python" ]]; then
            python_count=$((python_count + 1))
        else
            lang_extra="$lang_extra $lang_pkg"
        fi
        lang_specs="$lang_specs '${entry%%@*}$entry_sha'"
        if [[ "$lang_src" == "source" || "$lang_src" == override* ]]; then
            lang_alone="$entry"
        elif [[ -n "$lang_src" && "$lang_channels " != *" -c $lang_src "* ]]; then
            lang_channels="$lang_channels -c $lang_src"
        fi
    fi
done < "$YAML_FILE"
echo -e "$languages_line" >> "$RECIPE_FILE"
echo "export PYTHONNOUSERSITE=1" >> "$RECIPE_FILE"
echo "unset PYTHONPATH" >> "$RECIPE_FILE"
echo "# deactivate environment" >> "$RECIPE_FILE"
echo "${CONDA_EXE} deactivate | true" >> "$RECIPE_FILE"
echo "${CONDA_EXE} deactivate | true" >> "$RECIPE_FILE"
echo "# activate environment" >> "$RECIPE_FILE"
echo "${CONDA_EXE} activate ${ENV_INPUT}" >> "$RECIPE_FILE"
echo "mkdir -p \${CONDA_PREFIX}/bin" >> "$RECIPE_FILE"
echo "" >> "$RECIPE_FILE"
echo "export PYTHONNOUSERSITE=1" >> "$RECIPE_FILE"
echo "export | grep PYTHONNOUSERSITE" >> "$RECIPE_FILE"


echo "[coble-recipise] Clearing default channels." >&2
echo "# Channels section" >> "$RECIPE_FILE"
echo "${CONDA_EXE} config --env --remove-key channels 2>/dev/null || true" >> "$RECIPE_FILE"
echo "${CONDA_EXE} config --env --set channel_priority $PRIORITY" >> "$RECIPE_FILE"

# Exit if there is more than 1 r or python version
if [[ $r_count -gt 1 ]]; then
    echo "Error: More than one R version specified in languages section." >&2
    echo "N"
    echo "$RECIPE_FILE"
    exit 1
fi
if [[ $python_count -gt 1 ]]; then
    echo "Error: More than one Python version specified in languages section." >&2
    echo "N"
    echo "$RECIPE_FILE"
    exit 1
fi

# Other packages in languages are installed in the same command as R and python
if [[ -n "$lang_extra" && -n "$lang_alone" ]]; then
    echo "[coble-recipise] '$lang_alone' has to be installed on its own, so languages: cannot also have:$lang_extra - please move them to a conda: section and then resume" >&2
    echo "N"
    exit 1
fi

### 02 CHANNEL Checking ########################################
CURRENT_SECTION=""
while IFS= read -r line; do
    # Trim leading/trailing whitespace
    line="$(echo -e "${line//$NBSP/ }" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    if [[ "$line" == "channels:"* ]]; then
        CURRENT_SECTION="channels"
    elif [[ -z "$line" || "$line" == \#* ]]; then
        continue
    # anything that is not a list item ends the section
    elif [[ "$line" != "-"* ]]; then
        CURRENT_SECTION=""
    elif [[ "$CURRENT_SECTION" == "channels" && "$line" == "-"* ]]; then
        # remove trailing and leading white space
        channel_name="$(echo -e "${line#- }" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        echo "[coble-recipise] Adding channel: $channel_name" >&2
        echo "${CONDA_EXE} config --env --add channels $channel_name" >> "$RECIPE_FILE"
    fi
done < "$YAML_FILE"

### 02 MAIN TRANSLATION ###
echo "COBLE env creation commencing - see $RECIPE_FILE." >&2
echo "" >> "$RECIPE_FILE"
echo "# INSTALL SECTION FOR CONDA" >> "$RECIPE_FILE"
CURRENT_SECTION=""
gap=false
last_pkg=""
line_no=0
entry_count=0
while IFS= read -r line || [[ -n "$line" ]]; do
    line_no=$((line_no + 1))
    # Trim leading/trailing whitespace
    line="$(echo -e "${line//$NBSP/ }" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    if [[ "$line" == "flags:"* \
        || "$line" == "coble:"* \
        || "$line" == "channels:"* \
        || "$line" == "languages:"* \
        || "$line" == "conda-r:"* \
        || "$line" == "r-conda:"* \
        || "$line" == "conda-bioc:"* \
        || "$line" == "bioc-conda:"* \
        || "$line" == "conda:"* \
        || "$line" == "r-package:"* \
        || "$line" == "package-r:"* \
        || "$line" == "r-github:"* \
        || "$line" == "r-url:"* \
        || "$line" == "pip:"* \
        || "$line" == "bash:"* \
        || "$line" == "find:"* \
        || "$line" == "validate:"* \
        || "$line" == "comments:"* \
        || "$line" == "bioc-package:"* \
        || "$line" == "package-bioc:"* ]]; then
        CURRENT_SECTION="$line"
        # remove a trailing \ if needed
        remove_trailing_backslash "$RECIPE_FILE"
        if [[ "$gap" == true ]]; then
            echo "" >> "$RECIPE_FILE"
        fi
        gap=false
        last_pkg=""
        if [[ "$line" != "channels:" ]]; then
          echo "# $line" >> "$RECIPE_FILE"
        fi
        if [[ "$line" == "validate:"* ]]; then
            echo "# Validation section - creating and copying the validation to CONDA_PREFIX" >> "$RECIPE_FILE"
            echo ": > \$CONDA_PREFIX/bin/validate.sh" >> "$RECIPE_FILE"
            echo "echo '#!/usr/bin/env bash' >> \$CONDA_PREFIX/bin/validate.sh" >> "$RECIPE_FILE"
            VALIDATED=true
        fi
        if [[ "$line" == *conda* ]]; then
          echo "${CONDA_ALIAS} install -y --solver=${SOLVER} ${NO_DEPS_CONDA:-$UPDATE_CONDA} \\" >> "$RECIPE_FILE"
        fi
    # any other bare "word:" line is an unhandled/unknown section - a recipe is
    # meant to be reproduced exactly, so refuse to silently drop part of it
    elif [[ "$line" =~ ^([a-zA-Z0-9_-]+):$ ]]; then
        echo "[coble-recipise] This is an invalid header \"$line\" please fix the recipe file and then resume" >&2
        echo "N"
        exit 1
    elif [[ "$CURRENT_SECTION" == "validate:"* ]]; then
        line="${line#- }"
        echo "[coble-recipise] Adding line to validate: $line" >&2
        echo "echo \"${line//\"/\\\"}\" >> \${CONDA_PREFIX}/bin/validate.sh" >> "$RECIPE_FILE"
    elif [[ -n "$CURRENT_SECTION" && "$line" == "-"* ]] || [[ "$CURRENT_SECTION" == "bash:"* ]]; then
        entry_count=$((entry_count + 1))
        line="${line#- }"
        pkg_entry="${line%%#*}"  # remove comments
        pkg_entry="${pkg_entry## }"  # remove leading whitespace
        pkg_entry="${pkg_entry%% }"  # remove trailing whitespace
        entry_sha=""
        if [[ "$CURRENT_SECTION" == *conda*:* || "$CURRENT_SECTION" == "languages:"* ]]; then
            split_sha256 "$pkg_entry"
            pkg_entry="$entry_only"
        fi
        # split the line to all the bits before the # and after

        IFS='@' read -r pkg src path <<< "$pkg_entry"
        IFS='=' read -r pkg_only ver <<< "$pkg"
        pkg="$pkg$entry_sha"

        # a gap in a conda section is allowed, but could mean a header was deleted
        if [[ "$CURRENT_SECTION" == *conda*:* ]]; then
            if [[ "$gap" == true && -n "$last_pkg" ]]; then
                echo "[coble-recipise] WARNING: blank line between '$last_pkg' and '$pkg_only' in ${CURRENT_SECTION%%:*}: - treating them as the same section. If a header is missing above '$pkg_only', please add it." >&2
            fi
            gap=false
            last_pkg="$pkg_only"
        fi

        # For flags, parse directive and value from 'directive = value' format
        if [[ "$CURRENT_SECTION" == "channels:"* ]]; then
            continue
        elif [[ "$CURRENT_SECTION" == "coble:"* ]]; then
            # metadata only - environment name is already resolved earlier from this section
            echo "# coble: $pkg_entry" >> "$RECIPE_FILE"
        elif [[ "$CURRENT_SECTION" == "flags:"* ]]; then
            directive="$(echo "$pkg_entry" | cut -d':' -f1)"
            value="$(echo "$pkg_entry" | cut -d':' -f2-)"
            directive="${directive## }"
            directive="${directive%% }"

            # allow a <key=val,key=val> condition suffix on the directive, e.g. export<os=darwin,arch=arm64>
            # this is resolved NOW, against the machine coble-recipise.sh is running on -
            # the recipe.sh it writes is the already-resolved result for THIS machine, not a
            # portable script that re-checks uname when it's run later.
            condition=""
            if [[ "$directive" =~ ^([a-zA-Z0-9_-]+)\<([^\>]*)\>$ ]]; then
                directive="${BASH_REMATCH[1]}"
                condition="${BASH_REMATCH[2]}"
            fi
            condition_met=true
            if [[ -n "$condition" ]]; then
                actual_os="$(uname -s)"
                actual_arch="$(uname -m)"
                IFS=',' read -ra cond_pairs <<< "$condition"
                for pair in "${cond_pairs[@]}"; do
                    ckey="$(echo "${pair%%=*}" | tr '[:upper:]' '[:lower:]')"
                    cval="$(echo "${pair#*=}" | tr '[:upper:]' '[:lower:]')"
                    case "$ckey" in
                        os)
                            case "$cval" in
                                darwin|mac|macos) [[ "$actual_os" == "Darwin" ]] || condition_met=false ;;
                                linux) [[ "$actual_os" == "Linux" ]] || condition_met=false ;;
                                *) [[ "$(echo "$actual_os" | tr '[:upper:]' '[:lower:]')" == "$cval" ]] || condition_met=false ;;
                            esac
                            ;;
                        arch)
                            case "$cval" in
                                arm64|aarch64) [[ "$actual_arch" == "arm64" || "$actual_arch" == "aarch64" ]] || condition_met=false ;;
                                x86_64|amd64) [[ "$actual_arch" == "x86_64" || "$actual_arch" == "amd64" ]] || condition_met=false ;;
                                *) [[ "$(echo "$actual_arch" | tr '[:upper:]' '[:lower:]')" == "$cval" ]] || condition_met=false ;;
                            esac
                            ;;
                    esac
                done
            fi

            directive_lower=$(echo "$directive" | tr '[:upper:]' '[:lower:]')
            value="${value## }"
            value="${value%% }"
            value_lower=$(echo "$value" | tr '[:upper:]' '[:lower:]')
            if [[ "${directive_lower}" == "dependencies" && "$value_lower" == "true" ]]; then
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                DEPS_CONDA=""
                NO_DEPS_CONDA=""
                DEPS_PYTHON=""
                DEPS_R="TRUE"
            elif [[ "${directive_lower}" == "dependencies" && "$value_lower" == "false" ]]; then
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                DEPS_CONDA="--no-deps"
                NO_DEPS_CONDA="--no-deps"
                DEPS_PYTHON="--no-deps"
                DEPS_R="FALSE"
            elif [[ "${directive_lower}" == "dependencies" && "$value_lower" == "na" ]]; then
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                DEPS_CONDA=""
                NO_DEPS_CONDA=""
                DEPS_PYTHON=""
                DEPS_R="NA"
            elif [[ "${directive_lower}" == "export" ]]; then
                if [[ -n "$condition" ]]; then
                    if [[ "$condition_met" == true ]]; then
                        echo "[coble-recipise] Conditional export on $condition. This machine is $(uname -s)/$(uname -m), adding $value" >&2
                        echo "${CONDA_EXE} env config vars set ${value}" >> "$RECIPE_FILE"
                        echo "export ${value}" >> "$RECIPE_FILE"
                    else
                        echo "[coble-recipise] Conditional export on $condition. This machine is $(uname -s)/$(uname -m), skipping $value" >&2
                    fi
                else
                    echo "${CONDA_EXE} env config vars set ${value}" >> "$RECIPE_FILE"
                    echo "export ${value}" >> "$RECIPE_FILE"
                fi
            elif [[ "${directive_lower}" == "alias" ]]; then
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                CONDA_ALIAS="$value"
            elif [[ "${directive_lower}" == "cran-repo" ]]; then
                if [[ "$R_INSTALLED" != true ]]; then
                    echo "[coble-recipise] cran-repo sets the CRAN mirror in R's own settings, but R hasn't been installed yet at this point in the recipe - move this 'flags: - cran-repo: ...' line to after 'languages:' (a separate flags: block is fine) and then resume." >&2
                    echo "N"
                    exit 1
                fi
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                CRAN_REPO="$value"
                echo "echo 'options(repos=c(CRAN=\"$CRAN_REPO\"))' >> \${CONDA_PREFIX}/lib/R/etc/Rprofile.site" >> "$RECIPE_FILE"
            elif [[ "${directive_lower}" == "r-helpers" ]]; then
                if [[ "$value_lower" != "true" && "$value_lower" != "false" ]]; then
                    echo "[coble-recipise] r-helpers must be true or false, not '$value' - please fix the recipe file and then resume" >&2
                    echo "N"
                    exit 1
                elif [[ "$R_INSTALLED" == true ]]; then
                    echo "[coble-recipise] r-helpers has no effect once R is installed - move this 'flags: - r-helpers: ...' line to before 'languages:' and then resume" >&2
                    echo "N"
                    exit 1
                fi
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                R_HELPERS="$value_lower"
            elif [[ "${directive_lower}" == "ncpus" ]]; then
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                NCPUS="$value"
            elif [[ "${directive_lower}" == "solver" ]]; then
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                SOLVER="$value"
            elif [[ "${directive_lower}" == "priority" ]]; then
                PRIORITY="$value"
                echo "${CONDA_EXE} config --env --set channel_priority $PRIORITY" >> "$RECIPE_FILE"
            elif [[ "${directive_lower}" == "channel" ]]; then
                echo "${CONDA_EXE} config --env --add channels $value" >> "$RECIPE_FILE"
            elif [[ "${directive_lower}" == "updates" && "$value_lower" == "false" ]]; then
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                UPDATE_CONDA="--no-update-deps"
                UPDATE_R="never"
                #="FALSE"
            elif [[ "${directive_lower}" == "updates" && "$value_lower" == "true" ]]; then
                echo "# Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                UPDATE_CONDA="--update-deps"
                UPDATE_R="always"
                #UPDATE_BIOC="TRUE"
            elif [[ "${directive_lower}" == "updates" && "$value_lower" == "default" ]]; then
                echo "# R Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                # don't do anything to conda
                UPDATE_R="default"
            elif [[ "${directive_lower}" == "updates" ]]; then
                echo "# Conda Flag: Directive: $directive, Value: $value_lower" >> "$RECIPE_FILE"
                UPDATE_CONDA="$value_lower"
                # don't do anything to R

            elif [[ "${directive_lower}" == "network-viz" && "${value_lower}" == "true" ]]; then
                echo "# Tools for network graph of r-packages" >> "$RECIPE_FILE"
                echo "${CONDA_ALIAS} install -y --solver=${SOLVER} --no-update-deps -c conda-forge r-tidyverse r-visnetwork r-igraph r-ggraph" >>  "$RECIPE_FILE"
                echo "" >> "$RECIPE_FILE"

            elif [[ "${directive_lower}" == "compile" ]]; then
                compile_key="$(echo "${value%%=*}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | tr '[:upper:]' '[:lower:]')"
                compile_val="$(echo "${value#*=}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
                compile_val_lower=$(echo "$compile_val" | tr '[:upper:]' '[:lower:]')
                case "$compile_key" in
                    tools)
                        if [[ "$compile_val_lower" != "false" ]]; then
                            echo "[coble-recipise] Adding compile tools ($compile_val) to recipe." >&2
                            echo "# Language compile tools" >> "$RECIPE_FILE"
                            gcc_platform=""
                            case "$(uname -s)-$(uname -m)" in
                                Linux-x86_64) gcc_platform="linux-64" ;;
                                Linux-aarch64|Linux-arm64) gcc_platform="linux-aarch64" ;;
                            esac
                            if [[ "$compile_val_lower" != "true" && -n "$gcc_platform" ]]; then
                                echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge 'gcc_$gcc_platform=$compile_val' 'gxx_$gcc_platform=$compile_val' 'gfortran_$gcc_platform=$compile_val' 'gcc=$compile_val' 'gxx=$compile_val' 'gfortran=$compile_val'" >> "$RECIPE_FILE"
                            else
                                if [[ "$compile_val_lower" != "true" ]]; then
                                    echo "[coble-recipise] WARNING: compile: tools=$compile_val is a gcc version, which is only pinned on Linux. Installing the default compilers on this machine." >&2
                                    echo "# gcc $compile_val is only pinned on Linux, using the default compilers" >> "$RECIPE_FILE"
                                fi
                                echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge compilers" >> "$RECIPE_FILE"
                            fi
                        else
                            echo "[coble-recipise] Not adding compile tools to recipe." >&2
                        fi
                        ;;
                    version)
                        ARCH=$(uname -m)
                        OS=$(uname -s | tr '[:upper:]' '[:lower:]')
                        echo "# Compile version $compile_val on $OS for architecture $ARCH" >> "$RECIPE_FILE"
                        add_ver=""
                        if [[ "$compile_val_lower" != "true" ]]; then
                            add_ver="=$compile_val"
                        fi
                        if [[ $OS == "linux" && $ARCH == "x86_64" ]]; then
                            echo "# Detected Linux x86_64 - using linux-64 compilers" >> "$RECIPE_FILE"
                            echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge sysroot_linux-64 c-compiler cxx-compiler" >>  "$RECIPE_FILE"
                            echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge 'gcc_linux-64$add_ver' 'gxx_linux-64$add_ver' 'gfortran_linux-64$add_ver'" >>  "$RECIPE_FILE"
                            echo "ln -sf \$CONDA_PREFIX/bin/x86_64-conda-linux-gnu-gcc \$CONDA_PREFIX/bin/gcc" >> "$RECIPE_FILE"
                            echo "ln -sf \$CONDA_PREFIX/bin/x86_64-conda-linux-gnu-g++ \$CONDA_PREFIX/bin/g++" >> "$RECIPE_FILE"
                            echo "ln -sf \$CONDA_PREFIX/bin/x86_64-conda-linux-gnu-gfortran \$CONDA_PREFIX/bin/gfortran" >> "$RECIPE_FILE"
                            # echo "ln -sf /usr/bin/ld \${CONDA_PREFIX}/x86_64-conda-linux-gnu/bin/ld" >> "$RECIPE_FILE"
                        elif [[ $OS == "linux" ]]; then
                            echo "# Detected Linux $ARCH - using generic linux compilers (no sysroot_linux-64, that's x86_64-only)" >> "$RECIPE_FILE"
                            echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge c-compiler cxx-compiler" >>  "$RECIPE_FILE"
                        elif [[ $OS == "darwin" ]]; then
                            echo "# Detected MacOS $ARCH - using osx compilers" >> "$RECIPE_FILE"
                            echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge c-compiler cxx-compiler" >>  "$RECIPE_FILE"
                        else
                            echo "# Unrecognized OS/architecture ($OS/$ARCH) - using generic compilers" >> "$RECIPE_FILE"
                            echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge c-compiler cxx-compiler" >>  "$RECIPE_FILE"
                        fi
                        ;;
                    paths)
                        if [[ "$compile_val_lower" == "true" ]]; then
                            echo "[coble-recipise] Adding default compile paths to recipe." >&2
                            echo "" >> "$RECIPE_FILE"
                            echo "umask 0022" >> "$RECIPE_FILE"
                            echo "" >> "$RECIPE_FILE"
                        else
                            echo "[coble-recipise] Not adding compile paths to recipe." >&2
                        fi
                        ;;
                    system)
                        if [[ "$compile_val_lower" == "true" ]]; then
                            echo "" >> "$RECIPE_FILE"
                            echo "# Including system dependencies for source installations" >> "$RECIPE_FILE"
                            echo "# Essential shared packages" >> "$RECIPE_FILE"
                            echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge libcurl libprotobuf libpng libtiff libjpeg-turbo gdal proj geos gsl nlopt hdf5 cairo freetype expat fontconfig harfbuzz fribidi imagemagick" >>  "$RECIPE_FILE"
                            if [[ $r_count -gt 0 ]]; then
                                echo "# System r packages" >> "$RECIPE_FILE"
                                echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge librsvg udunits2" >> "$RECIPE_FILE"
                                echo "# Essential r packages" >> "$RECIPE_FILE"
                                echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge r-cpp11 r-openssl r-rsqlite r-essentials r-rsvg" >>  "$RECIPE_FILE"
                                echo "" >> "$RECIPE_FILE"
                            fi
                            if [[ $python_count -gt 0 ]]; then
                                echo "# Essential python packages" >> "$RECIPE_FILE"
                                echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge cython protobuf" >> "$RECIPE_FILE"
                                echo "" >> "$RECIPE_FILE"
                            fi
                            echo "# Language build tools" >> "$RECIPE_FILE"
                            echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge libtool autoconf cmake pkg-config" >>  "$RECIPE_FILE"
                            echo "# Language core system libraries" >> "$RECIPE_FILE"
                            echo "${CONDA_ALIAS} install -y --solver=${SOLVER} $UPDATE_CONDA -c conda-forge zlib bzip2 xz libxcrypt openssl sqlite" >> "$RECIPE_FILE"
                        fi
                        ;;
                esac
            elif [[ "${directive_lower}" == "compile-tools" || "${directive_lower}" == "compile-version" || "${directive_lower}" == "compile-paths" || "${directive_lower}" == "system-tools" ]]; then
                echo "[coble-recipise] '$directive' has been replaced by 'compile: <key>=<value>' (tools=/version=/paths=/system=) - please fix the recipe file and then resume" >&2
                echo "N"
                exit 1
            fi
        elif [[ "$CURRENT_SECTION" == "languages:"* ]]; then
            # trim whitespace from src
            src="${src## }"    # remove leading spaces
            src="${src%% }"    # remove trailing spaces
            pkg_only="${pkg_only## }"
            pkg_only="${pkg_only%% }"
            if [[ "$pkg_only" != *"no-deps"* && -n "$lang_extra" && -n "$lang_specs" ]]; then
                echo "${CONDA_ALIAS} install -y --solver=${SOLVER} ${DEPS_CONDA}${lang_channels}${lang_specs}" >> "$RECIPE_FILE"
                lang_specs=""
            fi
            if [[ "$pkg_only" == *"no-deps"* ]]; then
                DEPS_CONDA="--no-deps"
            elif [[ "$pkg_only" == "r-base" ]]; then
                R_INSTALLED=true
                # R may need compilers for itself so simlink the system tools into the env first
                echo "CONDA_BASE=\$(conda info --base)" >> "$RECIPE_FILE"
                echo "ARCH=\$(uname -m)" >> "$RECIPE_FILE"
                echo "" >> "$RECIPE_FILE"
                if [[ -n "$lang_extra" ]]; then
                    : # already installed, together with the other packages
                elif [[ "$src" == "" ]]; then
                    echo "# deps: $DEPS_CONDA" >> "$RECIPE_FILE"
                    echo "${CONDA_ALIAS} install -y --solver=${SOLVER} ${DEPS_CONDA} '$pkg'" >> "$RECIPE_FILE"
                elif [[ "$src" == "source" ]]; then
                    echo "[coble-recipise] R source installation requested" >&2
                    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
	                echo "# R source installation requested" >> "$RECIPE_FILE"
                    echo "bash \"$script_dir/coble-r-source.sh\" \"$ver\"" >> "$RECIPE_FILE"
                elif [[ "$src" == override* ]]; then
                    channels=$(echo "$src" | cut -d':' -f2-)
                    channels="-c $(echo "$channels" | sed 's/,/ -c /g')"
                    channels="--override-channels $channels"
                    echo "${CONDA_ALIAS} install -y --solver=${SOLVER} ${DEPS_CONDA} $channels '$pkg'" >> "$RECIPE_FILE"
                else
                    echo "${CONDA_ALIAS} install -y --solver=${SOLVER} ${DEPS_CONDA} -c $src '$pkg'" >> "$RECIPE_FILE"
                fi
                if [[ "$src" != "source" && "$R_HELPERS" == true ]]; then
                    echo "${CONDA_ALIAS} install -y --solver=${SOLVER} ${DEPS_CONDA} r-remotes r-biocmanager r-renv" >> "$RECIPE_FILE"
                fi
                if [[ "$src" != "source" ]]; then
                    # R edits this file, which is shared with the conda package cache, so give the environment its own copy
                    echo "cp \${CONDA_PREFIX}/lib/R/doc/html/packages.html \${CONDA_PREFIX}/packages.tmp && mv \${CONDA_PREFIX}/packages.tmp \${CONDA_PREFIX}/lib/R/doc/html/packages.html || true" >> "$RECIPE_FILE"
                fi
            elif [[ "$pkg_only" == "python" ]]; then
                if [[ -n "$lang_extra" ]]; then
                    : # already installed, together with the other packages
                elif [[ "$src" == "" ]]; then
                    echo "${CONDA_ALIAS} install -y --solver=${SOLVER} ${DEPS_CONDA} '$pkg'">> "$RECIPE_FILE"
                else
                    echo "${CONDA_ALIAS} install -y --solver=${SOLVER} ${DEPS_CONDA} -c $src '$pkg'" >> "$RECIPE_FILE"
                fi
                echo "python -m site" >> "$RECIPE_FILE"
                echo "${CONDA_EXE} env config vars set PYTHONNOUSERSITE=1" >> "$RECIPE_FILE"
                echo "export PYTHONNOUSERSITE=1" >> "$RECIPE_FILE"
            fi
        elif [[ "$CURRENT_SECTION" == "conda-r:"* || "$CURRENT_SECTION" == "r-conda:"*  ]]; then
            if [[ "$src" != "" ]]; then
                echo "'$src::r-$pkg' \\" >> "$RECIPE_FILE"
            else
                echo "'r-$pkg' \\" >> "$RECIPE_FILE"
            fi
        elif [[ "$CURRENT_SECTION" == "conda-bioc:"* || "$CURRENT_SECTION" == "bioc-conda:"*  ]]; then
            if [[ "$src" != "" ]]; then
                echo "'$src::bioconductor-$pkg' \\" >> "$RECIPE_FILE"
            else
                echo "'bioconductor-$pkg' \\" >> "$RECIPE_FILE"
            fi
        elif [[  "$CURRENT_SECTION" == "conda:"* ]]; then
            if [[ "$src" != "" ]]; then
                conda_spec="$src::$pkg"
            else
                conda_spec="$pkg"
            fi
            # quote version ranges and sha256, or bash treats < and > as files and [ ] as a pattern
            if [[ "$conda_spec" == *[\<\>\|\*\[]* && "$conda_spec" != *[\"\']* ]]; then
                conda_spec="'$(echo "$conda_spec" | sed 's/[[:space:]]*$//')'"
            fi
            echo "$conda_spec \\" >> "$RECIPE_FILE"
        elif [[ "$CURRENT_SECTION" == "package-r:"* || "$CURRENT_SECTION" == "r-package:"* ]]; then
            if [[ -n "$ver" && ( -z "$src" || "$src" == "CRAN"* || "$src" == "RSPM"* ) ]]; then
                # finds current and archived versions, and fails if there is no such version
                echo "Rscript -e 'remotes::install_version(\"$pkg_only\", version=\"${ver//[[:space:]]/}\", repos=\"https://cran.r-project.org\", dependencies=FALSE, upgrade=\"never\")'" >> "$RECIPE_FILE"
            elif [[ "$src" == "r-forge"* ]]; then
                echo "Rscript -e 'install.packages(\"${pkg_only}\", repos=\"https://R-Forge.R-project.org\", dependencies=$DEPS_R, Ncpus=$NCPUS)'" >> "$RECIPE_FILE"
            else
                echo "Rscript -e 'install.packages(\"${pkg_only}\", repos=\"${CRAN_REPO}\", dependencies=$DEPS_R, Ncpus=$NCPUS)'" >> "$RECIPE_FILE"
            fi
        elif [[ "$CURRENT_SECTION" == "r-version:"* ]]; then

            echo "Rscript -e 'remotes::install_version(\"$pkg_only\", version=\"$ver\", repos=\"${CRAN_REPO}\", dependencies=$DEPS_R, upgrade=\"$UPDATE_R\", Ncpus=$NCPUS)'" >> "$RECIPE_FILE"

        elif [[ "$CURRENT_SECTION" == "r-github:"* || "$CURRENT_SECTION" == "github-r:"* ]]; then
            # after the @ a full commit hash is a commit, anything else is a subfolder
            if [[ -n "$src" && ! "$src" =~ ^[0-9a-f]{40}$ ]]; then
                echo "Rscript -e 'remotes::install_github(\"$pkg_only\", dependencies=$DEPS_R, upgrade=\"$UPDATE_R\", subdir=\"$src\", Ncpus=$NCPUS)'" >> "$RECIPE_FILE"
            else
                echo "Rscript -e 'remotes::install_github(\"$pkg_entry\", dependencies=$DEPS_R, upgrade=\"$UPDATE_R\", Ncpus=$NCPUS)'" >> "$RECIPE_FILE"
            fi
        elif [[ "$CURRENT_SECTION" == "r-url:"* ]]; then
            if [[ -n "$src" ]]; then
                echo "Rscript -e 'remotes::install_url(\"$pkg_only\", repos=\"${CRAN_REPO}\",dependencies=$DEPS_R, upgrade=\"$UPDATE_R\", subdir=\"$src\", Ncpus=$NCPUS)'" >> "$RECIPE_FILE"
            else
                echo "Rscript -e 'remotes::install_url(\"$pkg_entry\", repos=\"${CRAN_REPO}\",dependencies=$DEPS_R, upgrade=\"$UPDATE_R\", Ncpus=$NCPUS)'" >> "$RECIPE_FILE"
            fi

        elif [[ "$CURRENT_SECTION" == "package-bioc:"* || "$CURRENT_SECTION" == "bioc-package:"* ]]; then
            if [[ -n "$ver" && "$pkg_only" == "BiocVersion" ]]; then
                # sets the Bioconductor release, eg 3.20 from 3.20.0
                echo "Rscript -e 'BiocManager::install(version=\"$(echo "${ver//[[:space:]]/}" | cut -d. -f1,2)\", ask=FALSE, update=FALSE)'" >> "$RECIPE_FILE"
            elif [[ -n "$ver" ]]; then
                echo "Rscript -e 'remotes::install_version(\"$pkg_only\", version=\"${ver//[[:space:]]/}\", repos=BiocManager::repositories(), dependencies=FALSE, upgrade=\"never\")'" >> "$RECIPE_FILE"
            else
                echo "Rscript -e 'BiocManager::install(\"${pkg_only}\", dependencies=$DEPS_R, Ncpus=$NCPUS)'" >> "$RECIPE_FILE"
            fi
        elif [[ "$CURRENT_SECTION" == "pip:"* ]]; then
            pip_pkg="$pkg"
            # remove comments, but not the #egg= part of an address
            line="$(sed -E 's/(^|[[:space:]]+)#.*//' <<< "$line")"
            pip_file="${line%%#*}"
            pip_file="${pip_file%%\?*}"
            # If the package name contains 'https' and does not start with 'git', prepend 'git+'
            # unless it is the address of a file to download
            if [[ "$pip_pkg" == https* && "$pip_file" =~ \.(whl|zip|tar\.gz|tar\.bz2|tgz)$ ]]; then
                echo "python -m pip install '${line}' $DEPS_PYTHON" >> "$RECIPE_FILE"
            elif [[ "$pip_pkg" == https* && "$pip_pkg" != git+* ]]; then
                echo "python -m pip install \"git+${pkg_entry}\" $DEPS_PYTHON" >> "$RECIPE_FILE"
            elif [[ "$pip_pkg" == https* ]]; then
                echo "python -m pip install '${pkg_entry}' $DEPS_PYTHON" >> "$RECIPE_FILE"
            #elif [[ -z "$ver" ]]; then
            #    echo "python -m pip install '${pkg_only}' $DEPS_PYTHON" >> "$RECIPE_FILE"
            else
                echo "python -m pip install '$line' $DEPS_PYTHON" >> "$RECIPE_FILE"
            fi

        elif [[ "$CURRENT_SECTION" == "bash:"* ]]; then
            echo "[coble-recipise] Adding bash command: $pkg_entry" >&2
            # Preserve literal \n in bash commands
            echo "${line//\\n/\\\\n}" >> "$RECIPE_FILE"
        elif [[ "$CURRENT_SECTION" == "comments:"* ]]; then
            echo "# $pkg_entry" >> "$RECIPE_FILE"
        elif [[ "$CURRENT_SECTION" == "find:"* ]]; then
            echo "[coble-recipise] Finding: $pkg_only, version: $ver, source: $src" >&2
            script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
            # Build arguments array
            find_args=(--pkg "$pkg_only" --version "$ver")

            # Call and capture return value
            result=()
            while IFS= read -r line; do
                result+=("$line")
            done < <("$script_dir/coble-find.sh" "${find_args[@]}")

            pkg_manager="${result[0]}"
            recipe_line="${result[1]}"
            yaml_line="${result[2]}"
            if [[ $pkg_manager == "unknown" ]]; then
                echo "[coble-resolve] Unknown: $line" >&2
                echo "# Unknown package: $line" >> "$RECIPE_FILE"
            else
                echo "${recipe_line}" >> "$RECIPE_FILE"
            fi
        fi
    else
        # if it is a comment, hold it - don't let it interrupt an in-progress continuation
        if [[ "$line" == \#* ]]; then
            # mark with ^ to show, once flushed, it belongs to the block above
            comment_gather+="#^${line:1}"$'\n'
        # if line is a space we preserve it
        # except in a conda section, where it would split the install command
        elif [[ -z "$line" && "$CURRENT_SECTION" == *conda*:* ]]; then
            gap=true
        elif [[ -z "$line" ]]; then
            remove_trailing_backslash "$RECIPE_FILE"
            echo "" >> "$RECIPE_FILE"
        elif [[ "$CURRENT_SECTION" != "comments:"* ]]; then
            echo "[coble-recipise] Line $line_no is not understood \"$line\" - an entry needs to start with a - please fix the recipe file and then resume" >&2
            echo "N"
            exit 1
        fi
    fi
done < "$YAML_FILE"
# it may have emptied since the first check
if [[ $entry_count -eq 0 ]]; then
    echo "[coble-recipise] No packages were read from $YAML_FILE - has it finished saving? Nothing has been installed or deleted, check the file and then resume" >&2
    echo "N"
    exit 1
fi
# remove a trailing \ if needed
remove_trailing_backslash "$RECIPE_FILE"
echo "" >> "$RECIPE_FILE"
echo "# End of recipe" >> "$RECIPE_FILE"
echo "# Validation script setup" >> "$RECIPE_FILE"

# copy line for validation script if VAL__FILE is not ""
#echo "echo \"CONDA_PREFIX=\${CONDA_PREFIX}\"" >> "$RECIPE_FILE"
if [[ -n "$VAL_FILE" ]]; then
    echo "" >> "$RECIPE_FILE"
    echo "# Validate script available in environment at CONDA PREFIX: validate.sh" >> "$RECIPE_FILE"
    echo "cp $VAL_FILE \${CONDA_PREFIX}/bin/validate.sh" >> "$RECIPE_FILE"
elif [[ "$VALIDATED" != true ]]; then
    echo 'echo "#!/usr/bin/env bash" > ${CONDA_PREFIX}/bin/validate.sh' >> "$RECIPE_FILE"
    echo "echo 'echo \"COBLE validation: No script has been specified for $ENV_NAME environment.\"' >> \${CONDA_PREFIX}/bin/validate.sh" >> "$RECIPE_FILE"
    echo 'chmod +x ${CONDA_PREFIX}/bin/validate.sh' >> "$RECIPE_FILE"
fi
echo "chmod +x \${CONDA_PREFIX}/bin/validate.sh" >> "$RECIPE_FILE"

# if VAL_FOLDER is present, copy all files to bin (except validate.sh)
if [[ -n "$VAL_FOLDER" && -d "$VAL_FOLDER" ]]; then
    for vf in "$VAL_FOLDER"/*; do
        [[ -f "$vf" ]] || continue  # Skip if not a file
        vf_base=$(basename "$vf")

        # Skip validate.sh as it's copied separately
        [[ "$vf_base" == "validate.sh" ]] && continue

        echo "# Extra validation file: $vf_base" >> "$RECIPE_FILE"
        echo "cp $vf \${CONDA_PREFIX}/bin/$vf_base" >> "$RECIPE_FILE"
        echo "chmod +x \${CONDA_PREFIX}/bin/$vf_base" >> "$RECIPE_FILE"
    done
fi

# Copy recipe file to CONDA_PREFIX for reference
echo "[coble-recipise] cp $YAML_FILE ${CONDA_PREFIX}/" >&2
echo "mkdir -p \${CONDA_PREFIX}/coble-recipe" >> "$RECIPE_FILE"
echo "cp $YAML_FILE \${CONDA_PREFIX}/coble-recipe" >> "$RECIPE_FILE"

# copy all contents of coble/bin into bin of env for access to coble tools
echo "[coble-recipise] Copying coble tools into environment bin for access within environment" >&2
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "cp $script_dir/coble \${CONDA_PREFIX}/bin/" >> "$RECIPE_FILE"
echo "cp $script_dir/coble-* \${CONDA_PREFIX}/bin/" >> "$RECIPE_FILE"

echo "[coble-recipise] Recipe generation complete: $RECIPE_FILE" >&2
echo "" >> "$RECIPE_FILE"
echo "Y"
echo "$RECIPE_FILE"
echo "$ENV_INPUT"





