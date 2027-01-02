#!/bin/bash

echo "[coble-find] ***********************************" >&2

# Default values
pkg=""
ver=""
all=false
skip_variants=false
YAML_FILE=""
INCLUDE_R_FORGE=false # by default no as it is usually down

# Build variants and map
get_variant_manager() {
    case "$1" in
        "$pkg") echo "Conda (conda-forge)" ;;
        "r-$pkg") echo "Conda (r)" ;;
        "r-r$pkg") echo "Conda (r)" ;;
        "bioconductor-$pkg") echo "Conda (bioconda)" ;;
        *) echo "" ;;
    esac
}

# Parse arguments# Build variants and map
get_variant_manager() {
    case "$1" in
        "$pkg") echo "Conda (conda-forge)" ;;
        "r-$pkg") echo "Conda (r)" ;;
        "r-r$pkg") echo "Conda (r)" ;;
        "bioconductor-$pkg") echo "Conda (bioconda)" ;;
        *) echo "" ;;
    esac
}
while [[ $# -gt 0 ]]; do
  case $1 in
    --pkg) pkg="$2"; shift 2 ;;
    --version) ver="$2"; shift 2 ;;
    --all) all=true; shift ;;
    --skip-variants) skip_variants=true; shift ;;
    --include-r-forge) INCLUDE_R_FORGE=true; shift ;;
    --recipe) YAML_FILE="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

if [[ -z "$pkg" ]]; then
  echo "Usage: $0 --pkg <name> [--version <ver>] [--all]" >&2
  exit 1
fi

# jax==0.4 is the same as jax=0.4
ver="${ver#=}"

# keeps the version asked for and the ones that start with it, eg 0.4 finds 0.4.14, in version order
match_version() {
    sort -uV | grep -E "^${ver//./\\.}([._-]|\$)"
}

echo "[coble-find] ~~~ Searching for package: $pkg (version: ${ver:-any}) ~~~" >&2
#echo "[coble-find] ~~~ $all ~~~ $skip_variants ~~~ $YAML_FILE ~~~" >&2

# Helper: print results and install command
check_and_print() {
    local source=$1
    local pkg_name=$2
    local pkg_ver=$3
    local pkg_orig=$4
    local ver_orig=$5
    local channel=$6
    local note=$7

    if [[ -z "$pkg_name" ]]; then return; fi

    name_ver="$pkg_name"

    echo "[coble-found] $source, $pkg_name, $pkg_ver, $pkg_orig, $ver_orig, $channel, $note" >&2

    if [[ -n "$pkg_ver" ]]; then
        echo "  $pkg_name $pkg_ver" >&2
        name_ver="$pkg_name=$pkg_ver"
    else
        name_ver="$pkg_name"
    fi
    yaml_line="  - $name_ver"

    case $source in
        "Conda (bioconda)")
            recipe_line="conda install -y -c conda-forge -c $channel '$name_ver' --no-update-deps"
            #manager="conda-bioc:"
            manager="conda:"
            ;;
        "Conda (conda-forge)")
            recipe_line="conda install -y -c $channel '$name_ver' --no-update-deps"
            manager="conda:"
            if [[ "$name_ver" == r-base* || "$name_ver" == python* ]]; then
              manager="languages:"
            fi
            ;;
        "Conda (r)")
            recipe_line="conda install -y -c $channel '$name_ver' --no-update-deps"
            #manager="conda-r:"
            if [[ "$name_ver" == r-base* || "$name_ver" == python* ]]; then
              manager="languages:"
            fi
            manager="conda:"
            ;;
        "CRAN")
            recipe_line="Rscript -e 'install.packages(\"$pkg_name\", repos=\"https://cran.r-project.org\", dependencies=TRUE)'"
            manager="r-package:"
            ;;
        "CRAN (archive)")
            recipe_line="Rscript -e 'remotes::install_version(\"$pkg_name\", version=\"$pkg_ver\", repos=\"http://cran.us.r-project.org\", dependencies=TRUE)'"
            manager="r-package:"
            ;;
        "PyPI")
            [[ -n "$pkg_ver" ]] && name_ver="$pkg_name==$pkg_ver"
            recipe_line="python -m pip install $name_ver"
            manager="pip:"
            yaml_line="  - $name_ver"
            ;;
        "Bioconductor"*)
            if [[ -n "$pkg_ver" ]]; then
                #recipe_line="Rscript -e 'BiocManager::install(\"$pkg_name\", version=\"$pkg_ver\", dependencies=TRUE)'"
                recipe_line="Rscript -e 'remotes::install_version(\"$pkg_name\", version=\"$pkg_ver\", dependencies=TRUE, repos=BiocManager::repositories())'"
            else
                recipe_line="Rscript -e 'BiocManager::install(\"$pkg_name\", dependencies=TRUE)'"
            fi
            manager="bioc-package:"
            ;;
        "r-forge")
            recipe_line="Rscript -e 'install.packages(\"$pkg_name\", repos=c(\"http://R-Forge.R-project.org\"), dependencies=TRUE)'"
            manager="r-package:"
            channel="r-forge"
            ;;
        "r-github")
            recipe_line="Rscript -e 'remotes::install_github(\"$pkg_name\", dependencies=TRUE)'"
            manager="r-github:"
            yaml_line="  - $pkg_name"
            ;;
        "???-github")
            recipe_line="Rscript -e 'remotes::install_github(\"$channel\", dependencies=TRUE)'"
            manager="???-github:"
            yaml_line="  - $pkg_name"
            ;;
        "python-url")
            recipe_line="python -m pip install $pkg_name"
            manager="pip:"
            yaml_line="  - $pkg_name"
            ;;
    esac


    [[ -n "$channel" ]] && yaml_line+="@$channel"
    [[ -n "$note" ]] && yaml_line+=" # $note"

    if [[ $all == false ]]; then
        #echo "$manager"
        #echo "$recipe_line"
        #echo "$yaml_line"
        echo "found|$manager" >> "$YAML_FILE"
        echo "$yaml_line" >> "$YAML_FILE"
        #exit 0
    fi
}
###################################################################
### SEARCHING conda ######################
###################################################################
# Build variants and map
variants=("$pkg")

if [[ "$skip_variants" != true ]]; then
    variants+=("r-$pkg")
    variants+=("r-r$pkg")
    variants+=("bioconductor-$pkg")
fi

# Track what we've already found to avoid duplicates
found_combinations=""

for variant in "${variants[@]}"; do
     # Determine which manager label this variant belongs to
    manager="$(get_variant_manager "$variant")"
    # Safety check – skip empty variants (shouldn't happen, but defensive)

    if [[ -n "$variant" ]]; then
        for channel in bioconda conda-forge r; do
            # Query Anaconda API for all versions of this variant in the channel
            # Extract version fields from JSON
            # Remove duplicates and put in version order using sort -uV
            versions=$(curl -s "https://api.anaconda.org/package/$channel/$variant" | \
                      grep -o '"version": *"[^"]*"' | cut -d'"' -f4 | \
                      sort -uV)

            # Continue only if versions were returned
            if [[ -n "$versions" ]]; then
                # If a version was requested, filter to that version or the ones that start with it
                if [[ -n "$ver" ]]; then
                    versions=$(echo "$versions" | match_version)
                fi
                # Iterate through all matching versions
                while IFS= read -r version; do
                    if [[ -n "$version" ]]; then
                        # Create unique key to avoid duplicates across channels
                        combo_key="$variant|$version|$channel"
                        # Deduplicate using colon-delimited pseudo-set
                        case ":$found_combinations:" in
                            *":$combo_key:"*) continue ;;  # Skip if already processed
                        esac
                        # Mark this combination as seen
                        found_combinations="$found_combinations:$combo_key"
                        # Log discovery
                        echo "[coble-find] Found $variant version $version in channel $channel" >&2
                        # Pass result to printer function
                        check_and_print "$manager" "$variant" "$version" "$pkg" "$ver" "$channel"
                    fi
                done <<< "$versions"
            fi
        done
    fi
done

###################################################################
### SEARCHING r cran ######################
###################################################################

echo "[coble-find] Checking CRAN" >&2
cran_line=$(curl -s https://cran.r-project.org/src/contrib/PACKAGES | \
awk -v p="$pkg" '
  /^Package:/ {pkgname=$2}
  /^Version:/ && tolower(pkgname)==tolower(p) {print pkgname " " $2; exit}
')
IFS=' ' read -r cran_name cran_ver <<< "$cran_line"

if [[ -n "$cran_name" && -z "$ver" ]]; then
    check_and_print "CRAN" "$cran_name" "$cran_ver" "$pkg" "$ver" "CRAN"
else
    # the archive needs the exact capitals, so try the usual ones if the package is no longer on CRAN
    if [[ -n "$cran_name" ]]; then
        candidates=("$cran_name")
    else
        candidates=("$pkg" "$(echo $pkg | tr '[:lower:]' '[:upper:]')" "$(echo ${pkg:0:1} | tr '[:lower:]' '[:upper:]')${pkg:1}")
    fi
    for candidate in "${candidates[@]}"; do
        versions=$(curl -sf "https://cran.r-project.org/src/contrib/Archive/$candidate/" | \
                  grep -oE "\"${candidate//./\\.}_[0-9][^\"]*\.tar\.gz\"" | sed -E 's/.*_(.*)\.tar\.gz"/\1/')
        if [[ -n "$ver" ]]; then
            versions=$(printf '%s\n%s\n' "$versions" "$cran_ver" | match_version)
        else
            versions=$(echo "$versions" | sort -uV | tail -n 1)
        fi
        [[ -z "$versions" ]] && continue
        while IFS= read -r version; do
            if [[ "$version" == "$cran_ver" ]]; then
                check_and_print "CRAN" "$candidate" "$version" "$pkg" "$ver" "CRAN"
            else
                check_and_print "CRAN (archive)" "$candidate" "$version" "$pkg" "$ver" "CRAN"
            fi
        done <<< "$versions"
        break
    done
fi

###################################################################
### SEARCHING bioconductor ######################
###################################################################

echo "[coble-find] Checking Bioconductor" >&2
bioc_categories=("main" "experiment" "annotation" "workflows")
bioc_urls=(
  "https://bioconductor.org/packages/release/bioc/VIEWS"
  "https://bioconductor.org/packages/release/data/experiment/VIEWS"
  "https://bioconductor.org/packages/release/data/annotation/VIEWS"
  "https://bioconductor.org/packages/release/workflows/VIEWS"
)

for i in "${!bioc_categories[@]}"; do
  category="${bioc_categories[$i]}"
  url="${bioc_urls[$i]}"
  bio_line=$(curl -s "$url" | \
  awk -v p="$pkg" -v v="$ver" '
    /^Package:/ {pkgname=$2}
    /^Version:/ {
      if (tolower(pkgname)==tolower(p)) {
        pkgver=$2
        if (v=="" || tolower(pkgver)==tolower(v)) {
          print pkgname " " pkgver
          exit
        }
      }
    }
  ')
  if [[ -n "$bio_line" ]]; then
    IFS=' ' read -r pkg_name pkg_ver <<< "$bio_line"
    check_and_print "Bioconductor ($category)" "$pkg_name" "$pkg_ver" "$pkg" "$ver" ""
  fi
done

archive_releases=("3.14" "3.12" "3.10")
for rel in "${archive_releases[@]}"; do
  #echo "[coble-find] Checking archive $rel" >&2
  url="https://bioconductor.org/packages/${rel}/bioc/VIEWS"
  bio_line=$(curl -s "$url" | \
  awk -v p="$pkg" -v v="$ver" -v r="$rel" '
    /^Package:/ {pkg=$2}
    /^Version:/ {
      if (tolower(pkg)==tolower(p)) {
        ver=$2
        if (v=="" || tolower(ver)==tolower(v)) {
          print pkg " " ver
          exit
        }
      }
    }
  ')
  if [[ -n "$bio_line" ]]; then
    IFS=' ' read -r pkg_name pkg_ver <<< "$bio_line"
    check_and_print "Bioconductor archive ($rel)" "$pkg_name" "$pkg_ver" "$pkg" "$ver" ""
  fi
done

###################################################################
### SEARCHING pypi ######################
###################################################################
echo "[coble-find] Checking pypi" >&2
pypi=$(curl -sfL "https://pypi.org/simple/$pkg/")
if [[ -n "$pypi" && -z "$ver" ]]; then
    check_and_print "PyPI" "$pkg" "" "$pkg" "$ver" ""
elif [[ -n "$pypi" ]]; then
    # the versions come from the file names, leaving out the ones that were withdrawn
    versions=$(echo "$pypi" | grep '<a ' | grep -v 'data-yanked' | sed -E 's/<[^>]*>//g; s/^[[:space:]]+//; s/[[:space:]]+$//' | \
      awk '/\.whl$/ {split($0, p, "-"); print p[2]} /\.(tar\.gz|tar\.bz2|zip)$/ {sub(/\.(tar\.gz|tar\.bz2|zip)$/, ""); sub(/.*-/, ""); print}' | \
      match_version)
    while IFS= read -r version; do
        [[ -n "$version" ]] && check_and_print "PyPI" "$pkg" "$version" "$pkg" "$ver" ""
    done <<< "$versions"
fi
###################################################################
### SEARCHING github ######################
###################################################################
# the token goes in through a file, so it is not in the list of running programs
github_login() {
  [[ -n "$GITHUB_PAT" ]] && echo "header = \"Authorization: Bearer $GITHUB_PAT\""
}

# gives up on a stuck connection after 5 seconds and tries again
github_get() {
  curl -s --connect-timeout 5 --max-time 60 --retry 3 --retry-max-time 60 "$@"
}

# prints owner/repo, stars and year of the last update for each repo with exactly this name, best matches first
github_repos() {
  local q="$1"
  local url="https://api.github.com/search/repositories?per_page=100&q=${q}+in:name$2"
  local answer
  echo "[coble-find] Searching url $url" >&2
  answer=$(github_get -K <(github_login) "$url")
  if [[ "$answer" != *'"total_count"'* ]]; then
    echo "[coble-find] GitHub search failed for $q, check GITHUB_PAT is valid or try again in a minute" >&2
    echo "# GitHub search failed for $q, check GITHUB_PAT is valid or try again in a minute" >> "$YAML_FILE"
  fi
  echo "$answer" | grep -oE '"(full_name|pushed_at|stargazers_count)": *("[^"]*"|[0-9]+)' | tr -d '", ' | \
    awk '/^full_name:/ {repo=substr($0, 11)} /^pushed_at:/ {year=substr($0, 11, 4)} /^stargazers_count:/ {print repo, substr($0, 18), year}' | \
    grep -iE "/${q} "
}

# R packages have a DESCRIPTION file with a Package: line, at the top or in a subfolder
# the package name in it can differ, eg cdsrmodels in broadinstitute/cdsr_models
# the language is not used, as GitHub counts many R packages as C++
search_github_r() {
  local q="$1"
  local repo stars year folder found=0
  while read -r repo stars year; do
    for folder in "" "/r" "/$q"; do
      if github_get "https://raw.githubusercontent.com/$repo/HEAD$folder/DESCRIPTION" | grep -q "^Package:"; then
        check_and_print "r-github" "$repo$folder" "" "$q" "" "" "$stars stars, updated $year"
        found=$((found + 1))
        break
      fi
    done
    [[ $found -eq 5 ]] && break
  done < <(github_repos "$q" "" | head -n 10)
}
search_github_r "$pkg"

# Python projects need a pyproject.toml or setup.py for pip to install them
search_github_python() {
  local q="$1"
  local repo stars year file found=0
  while read -r repo stars year; do
    for file in pyproject.toml setup.py; do
      if github_get -f -o /dev/null "https://raw.githubusercontent.com/$repo/HEAD/$file"; then
        check_and_print "python-url" "git+https://github.com/$repo" "" "$q" "" "" "$stars stars, updated $year"
        found=$((found + 1))
        break
      fi
    done
    [[ $found -eq 5 ]] && break
  done < <(github_repos "$q" "+language:python" | head -n 10)
}
search_github_python "$pkg"
###################################################################
### SEARCHING github ??? ######################
###################################################################
#echo "[coble-find] Checking github any" >&2
search_github_any() {
  local q="$1"
  local url="https://api.github.com/search/repositories?q=${q}"
  echo "[coble-find] Searching url $url" >&2

  # Collect all repo URLs that match
  local results
  results=$(curl -s "$url" \
  | grep -o '"full_name": *"[^"]\+"' \
  | cut -d'"' -f4 \
  | paste -sd "," -)

  # Return concatenated string or empty
  if [[ -n "$results" ]]; then
     check_and_print "???-github" "$pkg" "" "$pkg" "" "${results}"
  fi
}
#search_github_any $pkg
###############################################################

###################################################################
### SEARCHING r-forge ######################
###################################################################
rforge-check() {
    local pkg=$1
    local code=$(curl -sL -o /dev/null -w "%{http_code}" "https://r-forge.r-project.org/projects/${pkg}/")
    if [ "$code" = "200" ]; then
        echo "✓ Found: https://r-forge.r-project.org/projects/${pkg}/"
    else
        echo ""
    fi
}

if [[ "$INCLUDE_R_FORGE" != true ]]; then
  echo "[coble-find] Skipping r-forge check as per settings" >&2
  exit 0
fi
echo "[coble-find] Checking r-forge" >&2
# Improved R-Forge package detection: look for tarballs in the contrib directory
#echo "[coble-find][debug] curl -s \"https://r-forge.r-project.org/src/contrib/\" | grep -oiE 'href=\"${pkg}_[^\"]+\\.tar\\.gz\"' | sed -E 's/^href=\"//;s/\"$//' | head -n1" >&2
rforge_pkg=$(rforge-check "$pkg")
#echo "[coble-find][debug] rforge_pkg='$rforge_pkg'" >&2
if [[ -n "$rforge_pkg" ]]; then
  check_and_print "r-forge" "$pkg" "" "$pkg" "$ver" "r-forge"
fi

