#!/usr/bin/env bash
# Capture the currently activated conda environment


############## All the possible captures of the environment go here #############
#   conda list --explicit
#   conda history
#   conda list --explicit --md5
#   conda list --explicit --md5
#   conda env export --from-history
#
#################################################################################

# The active environment, before .bashrc can activate another one
ACTIVE_ENV="$CONDA_DEFAULT_ENV"

# Initialize conda - try .bashrc first, fall back to conda init
if [ -f ~/.bashrc ]; then
    source ~/.bashrc
else
    # If .bashrc doesn't exist (e.g., in CI), initialize conda directly
    if command -v conda &> /dev/null; then
        eval "$(conda shell.bash hook)"
    fi
fi

# Usage: ./coble-capture.sh --frozen <recipe_file> [--env ENV]

# Default values
ENV_INPUT=""
RESULTS_DIR=""
KEEP_LOGS=0
AGGREGATE_TXT=""
SOURCE_RECIPE=""
HAS_R=0
DRY_RUN=false

show_help() {
	echo "Usage: $0 --export <recipe_file> [--env ENV]"
	echo "  --export  RECIPE   Specify output recipe file (optional, default: ./coble-reciped-reproduce.sh)"
	echo "  --env     ENV      Specify conda environment name or prefix (optional, default is current activated environment)"
	echo "  --recipe  CBL      Specify the original recipe, to list its bash steps (optional, default is the copy in the environment)"
    echo "  --debug            Keep interim logs for debugging (optional)"
	echo "  --dry-run          Show the commands that would be run without executing them"
    echo "  -h,--help          Show this help message and exit"
}

echo "[coble-export] Start processing arguments..." >&2

while [[ $# -gt 0 ]]; do
	key="$1"
	case $key in
		--env)
			ENV_INPUT="$2"
			shift; shift
			;;
		--frozen)
			AGGREGATE_TXT="$2"
			shift; shift
			;;
        --export)
			AGGREGATE_TXT="$2"
			shift; shift
			;;
		--recipe)
			SOURCE_RECIPE="$2"
			shift; shift
			;;
		--debug)
            KEEP_LOGS=1
            shift;
            ;;
		--dry-run)
			DRY_RUN=true
			shift;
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
# If dry run we simply exit
if [[ "$DRY_RUN" == true ]]; then
	echo "[coble-export] DRY RUN: Not executing capture stage" >&2
	exit 0
fi
# if there is no results file we have to exit
if [[ -z "$AGGREGATE_TXT" ]]; then
	echo "[coble-export] Error: --frozen output file must be specified." >&2
	show_help
	exit 1
fi
# Default results dur is the directory of the output file
if [[ $RESULTS_DIR == "" ]]; then
	RESULTS_DIR="$(dirname "$AGGREGATE_TXT")"
fi
echo "[coble-export] Capturing conda environment to $RESULTS_DIR" >&2

# Parse named arguments
# Use the active environment if --env is not given
if [[ -z "$ENV_INPUT" && -n "$ACTIVE_ENV" ]]; then
	ENV_INPUT="$ACTIVE_ENV"
	echo "[coble-export] No --env given, using the active environment: $ENV_INPUT" >&2
fi
if [[ -z "$ENV_INPUT" ]]; then
	echo "[coble-export] Please activate a conda environment or use --env to specify one." >&2
	show_help
	exit 1
fi

if [[ "$ENV_INPUT" == */* ]]; then
	ENV_FORMATTED="--prefix $ENV_INPUT"
    # take of the last / for the name
    ENV_NAME="${ENV_INPUT##*/}"
	# Check if the prefix directory exists and contains conda-meta
	if [[ ! -d "$ENV_INPUT" || ! -d "$ENV_INPUT/conda-meta" ]]; then
		echo "[coble-export] Error: The specified environment prefix does not exist or is not a valid conda environment: $ENV_INPUT" >&2
		exit 2
	fi
    echo "[coble-export] Activating environment: $ENV_INPUT" >&2
    conda activate $ENV_INPUT
else
	ENV_FORMATTED="--name $ENV_INPUT"
    ENV_NAME="$ENV_INPUT"
	# Check if the environment name exists in conda env list
	if ! conda env list | awk '{print $1}' | grep -qx "$ENV_INPUT"; then
		echo "[coble-export] Error: The specified environment name does not exist: $ENV_INPUT" >&2
		exit 2
	fi
    echo "[coble-export] Activating environment: $ENV_INPUT" >&2
    conda activate $ENV_INPUT
fi

echo "[coble-export] Using conda environment argument: $ENV_FORMATTED"

# Define output filenames
mkdir -p "$RESULTS_DIR"
TMP_CONDA_LIST_TXT="$RESULTS_DIR/coble_tmp_conda-packages-$ENV_NAME.txt"
TMP_PIP_FREEZE_TXT="$RESULTS_DIR/coble_tmp_pip-freeze-$ENV_NAME.txt"
TMP_R_PACKAGES_TXT="$RESULTS_DIR/coble_tmp_r-packages-$ENV_NAME.txt"
TMP_COMPILED_TXT="$RESULTS_DIR/coble_tmp_r-compiled-$ENV_NAME.txt"
TMP_NOTE_TXT="$RESULTS_DIR/coble_tmp_note-$ENV_NAME.txt"
TMP_AGGREGATE="$RESULTS_DIR/coble_tmp_coble-captured-$ENV_NAME.tmp"
TMP_SORTED1="$RESULTS_DIR/coble_tmp_coble-captured-sorted1-$ENV_NAME.tmp"
TMP_SORTED="$RESULTS_DIR/coble_tmp_coble-captured-sorted2-$ENV_NAME.tmp"

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "[coble-export] Running: conda list $ENV_FORMATTED" >&2
conda list $ENV_FORMATTED --show-channel-urls> "$TMP_CONDA_LIST_TXT"
ENV_DIR=$(sed -n 's/^# packages in environment at \(.*\):$/\1/p' "$TMP_CONDA_LIST_TXT")

# never write a login or token from an address into an export, eg https://oauth2:TOKEN@
HIDE_LOGIN='s#(https?://)[^/@[:space:]]+@#\1#g'

# Capture pip freeze output for provenance (e.g., GitHub installs)

#echo "[coble-capture] Running: conda run $ENV_FORMATTED python -m pip freeze > $TMP_PIP_FREEZE_TXT"
echo "[coble-export] Running: conda run $ENV_FORMATTED python -m pip freeze > $TMP_PIP_FREEZE_TXT"

if conda run $ENV_FORMATTED python --version &> /dev/null 2>&1; then
    #conda run $ENV_FORMATTED python -m pip freeze > "$TMP_PIP_FREEZE_TXT"
    conda run $ENV_FORMATTED conda run $ENV_FORMATTED python -m pip freeze | sed -E "$HIDE_LOGIN" > "$TMP_PIP_FREEZE_TXT"
else
    echo "Python not available in conda environment"
fi

# List all R packages with version and source
echo "[coble-export] Running: conda run $ENV_FORMATTED Rscript ... > $TMP_R_PACKAGES_TXT"
# if Rscript is in the environment, run the Rscript to get package info
if ! conda run $ENV_FORMATTED Rscript --version &> /dev/null 2>&1; then
	echo "    R is not available in conda environment" >&2
else
	RSCRIPT="$script_dir/coble-capture-r.R"
	if conda run $ENV_FORMATTED Rscript "$RSCRIPT" "$TMP_R_PACKAGES_TXT" "$TMP_COMPILED_TXT"; then
        echo "R script completed successfully"
    else
        echo "Rscript not found in environment" > "$TMP_R_PACKAGES_TXT"
    fi
fi

# Clear the aggregate file at the start
echo "[coble-export] Aggregating package lists into $AGGREGATE_TXT" >&2
:> "$TMP_AGGREGATE"
:> "$AGGREGATE_TXT"

# Write header (combine package and version)
echo -e "Manager\tPackage\tSource\tPath" > "$TMP_AGGREGATE"

# Process conda packages (skip lines containing 'pypi' and comments/headers)
while IFS= read -r line; do
	# Skip header, comments, and pypi lines
	[[ "$line" =~ ^#.*$ ]] && continue
	[[ "$line" == "" ]] && continue
	[[ "$line" == *pypi* ]] && continue
	# Parse: Name Version Build Channel
	pkg=$(echo "$line" | awk '{print $1}')
	ver=$(echo "$line" | awk '{print $2}')
	src=$(echo "$line" | awk '{print $4}')
	if [[ "$pkg" == r-* ]]; then
		manager="r-conda"
		pkg_no_r=${pkg#r-}
		pkgver="$pkg_no_r=$ver"
		echo -e "$manager\t$pkgver\t$src\t" >> "$TMP_AGGREGATE"
	elif [[ "$pkg" == bioconductor-* ]]; then
		manager="bioc-conda"
		pkg_no_r=${pkg#bioconductor-}
		pkgver="$pkg_no_r=$ver"
		echo -e "$manager\t$pkgver\t$src\t" >> "$TMP_AGGREGATE"
	else
			# Only add =version if version is not blank or 0
			if [[ -z "$ver" || "$ver" == "0" ]]; then
				pkgver="$pkg"
			else
				pkgver="$pkg=$ver"
			fi
		echo -e "conda\t$pkgver\t$src\t" >> "$TMP_AGGREGATE"
	fi
done < "$TMP_CONDA_LIST_TXT"

# Process R packages (skip header)
if [ -f "$TMP_R_PACKAGES_TXT" ]; then # && [ $HAS_R -eq 1 ]; then
	header_skipped=false
	while IFS= read -r line; do
		if ! $header_skipped; then
			header_skipped=true
			continue
		fi
		remote_type=$(echo -e "$line" | cut -f4)
		remote_url=$(echo -e "$line" | cut -f10)
        if [[ "$remote_type" == "github" ]]; then
			# Extract fields for install_github reproducibility
			pkg=$(echo -e "$line" | cut -f1)
			ver=$(echo -e "$line" | cut -f2)
			user=$(echo -e "$line" | cut -f6)
			repo=$(echo -e "$line" | cut -f5)
			sha=$(echo -e "$line" | cut -f8)
			subdir=$(echo -e "$line" | cut -f9)
			# Compose path as username/repo/subdir@sha
			path="$user/$repo"
			if [[ -n "$subdir" && "$subdir" != "NA" ]]; then
				path="$path/$subdir"
			fi
			path="$path@$sha"
			pkgver="$pkg=$ver"
			echo -e "r-github\t$pkgver\tgithub\t$path" >> "$TMP_AGGREGATE"
		# pinned CRAN and Bioconductor versions also have a url, but it moves when a new version is released
		elif [[ "$remote_type" == "url" && "$remote_url" != *cran*/src/contrib/* && "$remote_url" != *bioconductor*/src/contrib/* ]]; then
			pkg=$(echo -e "$line" | cut -f1)
			ver=$(echo -e "$line" | cut -f2)
			echo -e "r-url\t$pkg=$ver\turl\t$remote_url" >> "$TMP_AGGREGATE"
		elif [[ "$line" == *Bioconductor* ]]; then
            # Bioconductor packages
            pkg=$(echo -e "$line" | cut -f1)
            ver=$(echo -e "$line" | cut -f2)
            src="Bioconductor"
            path=""
            pkgver="$pkg=$ver"
            echo -e "bioc-package\t$pkgver\t$src\t$path" >> "$TMP_AGGREGATE"
        else
			# R columns: Package\tVersion\tSource\tRemoteType\tRemoteRepo\tRemoteUsername\tRemoteRef\tRemoteSha
			pkg=$(echo -e "$line" | cut -f1)
			ver=$(echo -e "$line" | cut -f2)
			src=$(echo -e "$line" | cut -f3)
			path=$(echo -e "$line" | cut -f8)
			# Set to blank if NA
			[[ "$ver" == "NA" ]] && ver=""
			[[ "$src" == "NA" ]] && src=""
			[[ "$path" == "NA" ]] && path=""
			# RSPM is a CRAN mirror, and coble writes r-forge in lower case
			[[ "$src" == "RSPM" ]] && src="CRAN"
			[[ "$src" == "R-Forge" ]] && src="r-forge" && path=""
			pkgver="$pkg=$ver"
			echo -e "r-package\t$pkgver\t$src\t$path" >> "$TMP_AGGREGATE"
		fi
	done < "$TMP_R_PACKAGES_TXT"
fi

# Process pip freeze (skip lines containing 'file://')
# if the file exsits
if [ -f "$TMP_PIP_FREEZE_TXT" ]; then
	while IFS= read -r line; do
		[[ "$line" == *file://* ]] && continue
		[[ "$line" == *feedstock_root* ]] && continue
		[[ "$line" == *build_artifacts* ]] && continue
		# pip freeze: pkg==ver or pkg @ git+url or pkg @ ...
		line=$(echo "$line" | xargs)
		if [[ -z "$line" ]]; then
			continue
		fi

		# installed with pip install -e: -e git+url@commit#egg=pkg
		line="${line#-e }"
		# a folder on this machine, added below with its version
		[[ "$line" == /* || "$line" == "#"* ]] && continue
		if [[ "$line" == "git+"* ]]; then
			path=$(sed -E -e 's/#egg=[^&]*&/#/' -e 's/#egg=.*//' <<< "$line")
			echo -e "pip\t$path\tpip\t" >> "$TMP_AGGREGATE"
		elif [[ "$line" == *" @ "* ]]; then
			pkg=$(echo "$line" | cut -d' ' -f1)
			src=$(echo "$line" | cut -d'@' -f2- | xargs)
			path="$src"
			if [[ "$src" == git+* ]]; then
				ver="0"
				vcs_host="github"
				if [[ "$src" == *gitlab* ]]; then
					vcs_host="gitlab"
				elif [[ "$src" == *bitbucket* ]]; then
					vcs_host="bitbucket"
				elif [[ "$src" == *sourcehut* ]]; then
					vcs_host="sourcehut"
				elif [[ "$src" == *azure* ]]; then
					vcs_host="azure"
				fi
				if [[ -z "$ver" || "$ver" == "0" ]]; then
					pkgver="$pkg"
				else
					pkgver="$pkg=$ver"
				fi
				echo -e "pip\t$path\tpip\t" >> "$TMP_AGGREGATE"
			else
				echo -e "pip\t$pkg @ $src\tpip\t" >> "$TMP_AGGREGATE"
			fi
		else
			pkg=$(echo "$line" | cut -d'=' -f1)
			ver=$(echo "$line" | cut -d'=' -f3)
			src="pypi"
			path=""
			pkgver="$pkg==$ver"
			echo -e "pip\t$pkgver\t$src\t$path" >> "$TMP_AGGREGATE"
		fi
	done < "$TMP_PIP_FREEZE_TXT"

	# pip gives a file path, not a version, for most conda packages and for anything else installed from a file
	# list the ones that no conda package owns, as nothing else in the export includes them
	conda_owned=$(grep -hoE 'site-packages/[^/"]+\.(dist|egg)-info' "$ENV_DIR"/conda-meta/*.json | sort -u)
	file_pip=$(
		for file in "$ENV_DIR"/lib/python3*/site-packages/*.dist-info/direct_url.json; do
			grep -qs '"file:' "$file" || continue
			info_dir=$(dirname "$file")
			grep -qxF "site-packages/$(basename "$info_dir")" <<< "$conda_owned" && continue
			awk '/^Name: / && !name { name = $2 } /^Version: / && !ver { ver = $2 } END { print name "==" ver }' "$info_dir/METADATA"
		done | sort -u
	)
	if [[ -n "$file_pip" ]]; then
		awk '{ print "pip\t" $0 "\tpypi\t" }' <<< "$file_pip" >> "$TMP_AGGREGATE"
	fi
fi

echo "[coble-export] Interim aggregated package list at $TMP_AGGREGATE"

# Now take the file created and rearrange it nicely

# Sort to a new tmp file, do not overwrite input
# I want to sort with a specific order to the managers: conda, r-conda, bioc-conda, r-github, r-package, bioc-package, pip
# To do this, I will add a prefix number to each manager for sorting, then remove it after sorting
# The packages installed by R keep the order they came in, as that is their dependency order
awk 'BEGIN {OFS="\t"}
    {
        prefix = "";
        if ($1 == "Manager") prefix = "1_";
        if ($1 == "conda") prefix = "2_";
        else if ($1 == "r-conda") prefix = "3_";
        else if ($1 == "bioc-conda") prefix = "4_";
        else if ($1 == "r-package" || $1 == "bioc-package" || $1 == "r-github" || $1 == "r-url") prefix = sprintf("5_%06d_", NR);
        else if ($1 == "pip") prefix = "8_";
        print prefix $0;
    }' "$TMP_AGGREGATE" | sort -k1,1 -k2,2 | sed -E 's/^[0-9]_([0-9]{6}_)?//' > "$TMP_SORTED1"

#(head -1 "$TMP_SORTED1"; tail -n +2 "$TMP_SORTED1" | grep "^conda\s" | grep -E "(icu|zlib|gcc|gxx|binutils|libc|libgcc|libstdcxx)"; tail -n +2 "$TMP_SORTED1" | grep -v -E "^conda\s.*(icu|zlib|gcc|gxx|binutils|libc|libgcc|libstdcxx)") > "$TMP_SORTED"

# Deduplicate assuming priority order top to bottom, and bring critical system libs to the top
(
  head -1 "$TMP_SORTED1"
  # Critical system libs first
  tail -n +2 "$TMP_SORTED1" | grep "^conda\s" | grep -E "(icu|zlib|gcc|gxx|binutils|libc|libgcc|libstdcxx)"
  # All other conda packages
  tail -n +2 "$TMP_SORTED1" | grep -E "^(conda|r-conda|bioc-conda)"
  # everything else
  tail -n +2 "$TMP_SORTED1" | grep -v -E "^(conda|r-conda|bioc-conda)"
) | awk -F'\t' 'NR==1 {print; next} {split($2, p, "="); pkg=tolower(p[1]); family=($1 ~ /^(r-|bioc-)/) ? "r" : "other"; if (!seen[family, pkg]++) print}' > "$TMP_SORTED"

# Loop through the TMP file and build a list variable with r-conda base and python and then echo the list out after
R_BASE_VERSION=""
PYTHON_VERSION=""
COMPILE_VERSION=""
echo "[coble-export] Detecting R and Python base versions from $TMP_AGGREGATE ..." >&2
while IFS=$'\t' read -r manager pkg src path; do
    #echo "[coble-export] Checking package: $manager | $pkg | $src"
    if [[ "$manager" == "r-conda" && "$pkg" == base=* ]]; then
        R_BASE_VERSION="r-base=${pkg#base=}@$src"
        HAS_R=1
        echo "[coble-export] R detected in environment."
    elif [[ "$manager" == "conda" && "$pkg" == python=* ]]; then
        PYTHON_VERSION="python=${pkg#python=}@$src"
        echo "[coble-export] Python detected in environment."
	elif [[ "$manager" == "conda" && ( "$pkg" == "gcc="* || "$pkg" == "gcc_linux-64="* || "$pkg" == "gcc_linux-aarch64="* || "$pkg" == "gcc_impl_linux-"* ) ]]; then
        COMPILE_VERSION="${pkg#*=}"
        echo "[coble-export] Compile tools detected in environment."
    fi
done < "$TMP_AGGREGATE"
echo "[coble-export] Detected r-conda base version: $R_BASE_VERSION" >&2
echo "[coble-export] Detected conda python version: $PYTHON_VERSION" >&2
# in the AGGREGATE_TXT file add the languages to the top
{
	CAPTURE_DATE=$(date '+%Y-%m-%d')
	CAPTURE_TIME=$(date '+%H:%M:%S %Z')
	CAPTURE_USER=$(whoami)
	echo -e "# COBLE:export, (c) ICR 2026"
	echo -e "# Capture date: $CAPTURE_DATE"
	echo -e "# Capture time: $CAPTURE_TIME"
	echo -e "# Captured by: $CAPTURE_USER"
	echo -e ""
	echo -e "coble:"
	echo -e ""
	echo -e "  - environment: $ENV_NAME"
	echo -e ""
	echo -e "channels:"
	{ conda config --env --show channels 2>/dev/null || conda config --show channels; } | grep -E '^[[:space:]]*-[[:space:]]' | sed 's/^[[:space:]]*-[[:space:]]*//' | awk '{lines[NR]=$0} END {for (i=NR; i>=1; i--) print lines[i]}' | while read -r channel; do
		echo "  - $channel"
	done
	#echo -e "  - defaults"
	#echo -e "  - r"
	#echo -e "  - bioconda"
	#echo -e "  - conda-forge"
	echo -e ""
	#echo -e "flags:"
	#echo -e "  - compile-tools: true"
	#echo -e "  - dependencies: false"
    #echo -e "  - priority: flexible"
    #echo -e ""
	echo -e "languages:"
    #echo -e "  - no-deps"
	if [[ -n "$R_BASE_VERSION" ]]; then
		echo -e "  - ${R_BASE_VERSION/=/==}"
	fi
	if [[ -n "$PYTHON_VERSION" ]]; then
		echo -e "  - ${PYTHON_VERSION/=/==}"
	fi
    # Get env vars and format for YAML
	echo -e "flags:"
	# on Linux the exact compiler packages are all listed below, a tools flag would add extra ones
	# on a Mac some compiler packages are left out below, so the flag is needed if there were any compilers
	if [[ "$(uname -s)" != "Linux" ]]; then
		if grep -qE "^conda[[:space:]](compilers|c-compiler|cxx-compiler|fortran-compiler|clang|clangxx|gfortran|(clang|clangxx|gfortran)_osx-[^=]*)=" "$TMP_AGGREGATE"; then
			echo -e "  - compile: tools=true"
		fi
	elif [[ -n "$COMPILE_VERSION" ]]; then
		echo -e "  # compiler: gcc $COMPILE_VERSION, installed from the exact packages listed below"
	fi
	echo -e "  - dependencies: false"
    echo -e "  - priority: flexible"
	conda env config vars list | sort | while IFS='=' read -r key value; do
		key="${key%% *}"
		value="${value## }"
		value="${value%% }"
		if [[ ! "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
			continue
		fi
    	# don't want to repat any of the settings that are the compiler tools we set elsewhere
		not_key=("CC" "CXX" "LD" "FC" "F77" "CFLAGS" "CXXFLAGS" "CPPFLAGS" "LDFLAGS")
		if [[ ! " ${not_key[@]} " =~ " ${key} " ]]; then
			echo "  - export: $key=\"$value\""
		fi
	done
} > "$AGGREGATE_TXT"

# Now loop through the sorted file and keep as a variable the current manager
current_manager=""
current_channel=""
header_skipped=false
seen_pkgver=""          # Use a colon-delimited string instead of associative array
my_find_list=()
while IFS=$'\t' read -r manager pkg src path; do
	if ! $header_skipped; then
		header_skipped=true
		continue
	fi
    # Deduplicate by manager and pkgver (case-insensitive), as R and conda packages can share a name
	pkgver_key="$(echo "$manager|$pkg" | tr '[:upper:]' '[:lower:]')"
	case ":$seen_pkgver:" in
        *":$pkgver_key:"*) continue ;;  # skip duplicates
    esac
	seen_pkgver="$seen_pkgver:$pkgver_key"
	# Skip packages that are system-related, start with an underscore, are System/Manual, or start with python=
    if [[ "$pkg" == _* ]] || \
		[[ "$manager" == "conda" && "${pkg%%=*}" =~ (^|[_-])(windows|osx|darwin|unix|system)([_-]|$) ]] || \
		#[[ "$src" == *System/Manual* ]] || \
		[[ "$pkg" == base=* ]] || \
		[[ "$pkg" == python=* ]]; then
			continue
	fi
    if [[  "$src" != "$current_channel"  && "$src" != *"unknown"*  ]]; then
        current_channel="$src"
    #	# New manager/channel section
		echo -e "" >> "$AGGREGATE_TXT"
		#echo -e "flags:" >> "$AGGREGATE_TXT"
        #echo -e "  - channel: $src" >> "$AGGREGATE_TXT"
		echo -e "$manager:" >> "$AGGREGATE_TXT"
		current_manager="$manager"
    elif [[ "$manager" != "$current_manager" ]]; then
		# New manager section
        echo "new manager: $manager"
		echo -e "" >> "$AGGREGATE_TXT"
        echo -e "$manager:" >> "$AGGREGATE_TXT"
		current_manager="$manager"
	fi
	if [[ "$manager" == "r-conda" || "$manager" == "bioc-conda" || "$manager" == "r-package" || "$manager" == "bioc-package" ]]; then
        if [[ HAS_R -eq 0 ]]; then
		    continue
		fi
    fi
	# conda reads =1.2 as anything starting with 1.2, and ==1.2 as exactly 1.2
	if [[ "$manager" == "conda" || "$manager" == "r-conda" || "$manager" == "bioc-conda" ]]; then
		pkg="${pkg/=/==}"
	fi
	outline=""
    if [[ "$src" == "pypi" || "$src" == "CRAN" || "$src" == "Bioconductor" || "$src" == "pip" ]]; then
		echo -e "  - $pkg" >> "$AGGREGATE_TXT"
	elif [[ "$manager" == "r-github" || "$manager" == "r-url" ]]; then
		echo -e "  - $path" >> "$AGGREGATE_TXT"
	elif [[ -n "$path" ]]; then
		echo -e "  - $pkg@$src@$path" >> "$AGGREGATE_TXT"
	elif [[ "$src" == *"System/Manual"* ]]; then
        my_find_list+=("$pkg")
    else
		echo -e "  - $pkg@$src" >> "$AGGREGATE_TXT"
	fi
done < "$TMP_SORTED"

# Put the note above the first section that matches
add_note() {
	awk -v section="$1" '
		NR == FNR { note = note $0 "\n"; next }
		!added && $0 ~ section { printf "%s", note; added = 1 }
		{ print }
	' "$TMP_NOTE_TXT" "$AGGREGATE_TXT" > "$TMP_NOTE_TXT.cbl"
	mv "$TMP_NOTE_TXT.cbl" "$AGGREGATE_TXT"
}

# pip packages compiled on this machine are labelled linux, ready-built downloads are labelled manylinux
compiled_pip=$(
	for file in "$CONDA_PREFIX"/lib/python3*/site-packages/*.dist-info/WHEEL "$CONDA_PREFIX"/lib/python3*/site-packages/*.egg-info/installed-files.txt; do
		[[ -f "$file" ]] || continue
		info_dir=$(dirname "$file")
		grep -qs 'file://' "$info_dir/direct_url.json" && continue
		if [[ "$file" == *WHEEL ]]; then
			grep -qE '^Tag: .*-linux_' "$file" && grep -qsE '^(pip|uv)$' "$info_dir/INSTALLER" || continue
			info_file="$info_dir/METADATA"
		else
			# very old pip has no labels, so look for compiled files
			grep -qE '\.so$' "$file" || continue
			info_file="$info_dir/PKG-INFO"
		fi
		awk '/^Name: / && !name { name = $2 } /^Version: / && !ver { ver = $2 } END { print "#  - " name "==" ver }' "$info_file"
	done | sort -u
)
if [[ -n "$compiled_pip" ]]; then
	{
		echo "# These pip packages were compiled when they were installed, so a rebuild may need compilers and tools such as cmake:"
		echo "$compiled_pip"
	} > "$TMP_NOTE_TXT"
	add_note '^pip:$'
fi

if [[ -n "$file_pip" ]]; then
	{
		echo "# These pip packages were installed from a file, not directly from PyPI, so a rebuild may not find the same version there:"
		sed 's/^/#  - /' <<< "$file_pip"
	} > "$TMP_NOTE_TXT"
	add_note '^pip:$'
fi

# R packages not from conda, that have code to compile
if [[ -f "$TMP_COMPILED_TXT" ]]; then
	compiled_r=$(awk -F'\t' '
		NR == FNR { needs[$1] = $2; next }
		$1 ~ /^(r-package|bioc-package|r-github|r-url)$/ && $3 !~ /System\/Manual/ {
			sub(/=.*/, "", $2)
			if ($2 in needs) print "#  - " $2 (needs[$2] != "" ? ": " needs[$2] : "")
		}
	' "$TMP_COMPILED_TXT" "$TMP_SORTED")
	if [[ -n "$compiled_r" ]]; then
		{
			echo "# These R packages have code to compile, so a rebuild on Linux needs compilers, and any system tools listed here:"
			echo "$compiled_r"
		} > "$TMP_NOTE_TXT"
		add_note '^(r-package|bioc-package|r-github|r-url):$'
	fi
fi

# Check if list has items and write out
if [[ ${#my_find_list[@]} -gt 0 ]]; then
    echo "" >> "$AGGREGATE_TXT"
    echo "# r-package(unknown source):" >> "$AGGREGATE_TXT"
    printf '#  - %s\n' "${my_find_list[@]}" | sort >> "$AGGREGATE_TXT"
fi

# Problems the Python packages already have, as comments, so that a rebuild can be compared
pip_check=$(PYTHONNOUSERSITE=1 conda run $ENV_FORMATTED python -m pip check 2>/dev/null)
pip_problems=$(grep -E ' requires .*not installed| has requirement | is not supported on this platform' <<< "$pip_check" | sort -u)
if [[ -n "$pip_problems" ]]; then
	echo "" >> "$AGGREGATE_TXT"
	echo "# pip check, problems found in this environment:" >> "$AGGREGATE_TXT"
	sed 's/^/#  - /' <<< "$pip_problems" >> "$AGGREGATE_TXT"
elif [[ "$pip_check" == *"No broken requirements"* ]]; then
	echo "" >> "$AGGREGATE_TXT"
	echo "# pip check, no problems found" >> "$AGGREGATE_TXT"
fi

# The same for the conda packages, as pip check cannot see them. Only this check, as the others read every file
conda_check=$(conda doctor -v consistency --prefix "$ENV_DIR" 2>/dev/null)
echo "" >> "$AGGREGATE_TXT"
if [[ "$conda_check" == *"environment is not consistent"* ]]; then
	echo "# conda doctor, problems found in this environment:" >> "$AGGREGATE_TXT"
	awk '
		function tidy(s) { sub(/^.*::/, "", s); gsub(/\[(version|build)=/, " ", s); gsub(/[]"\047]/, "", s); return s }
		/^[^ ].*:$/ { pkg = tidy($0); sub(/:$/, "", pkg); next }
		/^  (missing|inconsistent):/ { missing = /missing/; next }
		missing && /^ +- / { sub(/^ +- /, ""); print "#  - " pkg " requires " tidy($0) ", which conda has not installed"; next }
		/^ +(- )?expected: / { sub(/^ +(- )?expected: /, ""); expected = tidy($0) }
		/^ +(- )?installed: / { sub(/^ +(- )?installed: /, ""); installed = tidy($0) }
		expected != "" && installed != "" { print "#  - " pkg " requires " expected ", but conda has installed " installed; expected = installed = "" }
	' <<< "$conda_check" | sort -u >> "$AGGREGATE_TXT"
elif [[ "$conda_check" == *"environment is consistent"* ]]; then
	echo "# conda doctor, no problems found" >> "$AGGREGATE_TXT"
else
	echo "# conda doctor, this version of conda cannot check for missing packages" >> "$AGGREGATE_TXT"
fi

# List the bash steps of the original recipe as comments, as an export cannot reproduce them
if [[ -z "$SOURCE_RECIPE" ]]; then
	SOURCE_RECIPE=$(ls -t "$CONDA_PREFIX"/coble-recipe/*.cbl 2>/dev/null | grep -v "/${ENV_NAME}_export" | head -1)
fi
if [[ -f "$SOURCE_RECIPE" ]]; then
	bash_steps=$(awk '
		{ sub(/^[ \t]+/, ""); sub(/[ \t\r]+$/, "") }
		/^bash:/ { in_bash = 1; next }
		/^(coble|channels|flags|languages|conda|conda-r|r-conda|conda-bioc|bioc-conda|r-package|package-r|bioc-package|package-bioc|r-github|r-url|pip|find|validate|comments):/ { in_bash = 0 }
		in_bash { sub(/^- /, ""); if ($0 != "" && $0 !~ /^#/) print "#  - " $0 }
	' "$SOURCE_RECIPE" | sed -E "$HIDE_LOGIN")
	if [[ -n "$bash_steps" ]]; then
		echo "" >> "$AGGREGATE_TXT"
		echo "# bash steps in the original recipe, NOT run by this export:" >> "$AGGREGATE_TXT"
		echo "$bash_steps" >> "$AGGREGATE_TXT"
	fi
fi

echo "[coble-export] Final aggregated package list at $AGGREGATE_TXT" >&2

# Second export for this platform only, with the exact conda builds
# The platform comes from the environment, as it can differ from the machine
PLATFORM=$(cat "$ENV_DIR"/conda-meta/*.json 2>/dev/null | sed -n 's/.*"subdir": *"\([^"]*\)".*/\1/p' | grep -v noarch | head -1)
if [[ -z "$PLATFORM" ]]; then
	PLATFORM=$(conda config --show subdir | awk '{print $2}')
fi
PLATFORM_TXT="${AGGREGATE_TXT%.cbl}_${PLATFORM}.cbl"

# the sha256 of each package, from the records conda keeps in the environment
TMP_SHA_TXT="$RESULTS_DIR/coble_tmp_sha256-$ENV_NAME.txt"
sed -n -e 's/^  "name": "\(.*\)".*/name \1/p' -e 's/^  "sha256": "\([0-9a-f]\{64\}\)".*/sha256 \1/p' "$ENV_DIR"/conda-meta/*.json > "$TMP_SHA_TXT"

# reads the sha256s, the conda list, then the export twice: to find which packages it left out, then to write
awk -v platform="$PLATFORM" '
	function exact(pkg) {
		return ver[pkg] "=" build[pkg] "@" chan[pkg] ((pkg in sha) ? " sha256=" sha[pkg] : "")
	}
	FILENAME == ARGV[1] {
		if ($1 == "name") pkg_name = $2
		else sha[pkg_name] = $2
		next
	}
	FNR == 1 { pass++ }
	pass == 1 {
		if ($0 !~ /^#/ && NF >= 4 && $0 !~ /pypi/) { names[++n] = $1; ver[$1] = $2; build[$1] = $3; chan[$1] = $4 }
		next
	}
	/^[a-z-]+:$/ {
		conda_section = ($0 == "languages:" || $0 == "conda:" || $0 == "r-conda:" || $0 == "bioc-conda:")
		prefix = ($0 == "r-conda:") ? "r-" : ($0 == "bioc-conda:") ? "bioconductor-" : ""
	}
	{
		name = ""
		if (conda_section && /^  - /) {
			name = substr($0, 5)
			sub(/[=@].*/, "", name)
		}
		full = prefix name
	}
	pass == 2 { if (name != "") listed[full] = 1; next }
	# every compiler package is listed here, so the flag would only add extra ones
	/^  - compile: tools=/ { next }
	/^# Captured by/ {
		print
		print "# Platform: " platform " - exact versions, builds and sha256, for this platform only"
		next
	}
	name != "" && (full in build) { print "  - " name "=" exact(full); next }
	{ print }
	$0 == "conda:" && !added {
		for (i = 1; i <= n; i++) if (!(names[i] in listed)) print "  - " names[i] "=" exact(names[i])
		added = 1
	}
' "$TMP_SHA_TXT" "$TMP_CONDA_LIST_TXT" "$AGGREGATE_TXT" "$AGGREGATE_TXT" > "$PLATFORM_TXT"
echo "[coble-export] Platform export with exact builds at $PLATFORM_TXT" >&2


# Clean up temporary files
if [[ $KEEP_LOGS -eq 0 ]]; then
    echo "[coble-export] Cleaning up temporary files..."
    rm -f "$TMP_SHA_TXT" "$TMP_COMPILED_TXT" "$TMP_NOTE_TXT" "$TMP_CONDA_LIST_TXT" "$TMP_PIP_FREEZE_TXT" "$TMP_R_PACKAGES_TXT" "$TMP_AGGREGATE" "$TMP_SORTED1" "$TMP_SORTED"
elif [[ $KEEP_LOGS -eq 1 ]]; then
    echo "[coble-export] Temporary files retained for inspection:" >&2
    echo "  $TMP_CONDA_LIST_TXT" >&2
    echo "  $TMP_PIP_FREEZE_TXT" >&2
    echo "  $TMP_R_PACKAGES_TXT" >&2
    echo "  $TMP_SORTED1" >&2
    echo "  $TMP_SORTED" >&2
    echo "  $TMP_AGGREGATE" >&2
fi

echo "[coble-export] Export complete. Output written to $AGGREGATE_TXT" >&2

# Only environments built by coble have this folder
if [[ -d "$CONDA_PREFIX/coble-recipe" ]]; then
	echo "[coble-export] Copying the exports to $CONDA_PREFIX/coble-recipe" >&2
	cp "$AGGREGATE_TXT" "$CONDA_PREFIX/coble-recipe/${ENV_NAME}_export.cbl"
	cp "$PLATFORM_TXT" "$CONDA_PREFIX/coble-recipe/${ENV_NAME}_export_${PLATFORM}.cbl"
fi
