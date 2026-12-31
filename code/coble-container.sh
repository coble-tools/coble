#!/usr/bin/env bash

# Keep the original args around in case we need to hand off to coble-platform.sh below
ORIGINAL_ARGS=("$@")

# Default values
ENV_NAME=""
INPUT_RECIPE=""
containers="docker,singularity"
IMAGE_NAME=""
DUAL_CI=false
DUAL=""
VAL_FILE=""
VAL_FOLDER=""
DRY_RUN=false
CODE_SOURCE=""
SKIP_ERRORS=false
UBUNTU="22.04"
PLATFORM=""

# Help function
show_help() {
    cat << EOF
Usage: $(basename "$0") [OPTIONS]

Build Docker and Singularity containers from COBLE recipes.

OPTIONS:
    --env NAME          Name for the container environment (required)
    --recipe PATH        Path to the .cbl recipe file (required)
    --containers TYPE    Comma-separated list of containers to build: docker,singularity or docker,apptainer
    --image NAME         Name for the Docker image (default: cbl-ENV_NAME)
    --dry-run            Show the build commands without executing them
    --rebuild            Force rebuild of the Docker image without using cache
    --code-source SOURCE COBLE version used inside the container: a tag, SHA, main or local (default: the version of this coble)
    --platform PLATFORM  Build for a specific platform via buildx (e.g. linux/arm64) - delegates to coble-platform.sh
    -h, --help          Show this help message

# Then test the image
docker run --rm -it cbl-carbine-arm64 /bin/bash

EXAMPLES:
    # Build both Docker and Singularity containers
    $(basename "$0") --env basic --recipe config/basic.cbl

    # Only build Docker image
    $(basename "$0") --env basic --recipe config/basic.cbl --containers docker

    # Only build Singularity image (does not need Docker)
    $(basename "$0") --env basic --recipe config/basic.cbl --containers singularity

    # Build mac and linuc
    $(basename "$0") --env basic --recipe config/basic.cbl --dual mac

EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --env)
            ENV_NAME="$2"
            shift 2
            ;;
        --recipe)
            INPUT_RECIPE="$2"
            shift 2
            ;;
        --containers)
            containers="$2"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --image)
            IMAGE_NAME="$2"
            shift 2
            ;;
        --code-source)
            CODE_SOURCE="$2"
            shift 2
            ;;
        --ubuntu)
            UBUNTU="$2"
            shift 2
            ;;
        --rebuild|"")
            shift
            ;;
        --skip-errors)
            SKIP_ERRORS=true
            shift
            ;;
        --dual-ci)
            DUAL_CI=true
            shift
            ;;
        --dual)
            DUAL="$2"
            shift 2
            ;;
        --validate)
            VAL_FILE="$2"
            shift 2
            ;;
        --val-folder)
            VAL_FOLDER="$2"
            shift 2
            ;;
        --platform)
            PLATFORM="$2"
            shift 2
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        *)
            echo "Error: Unknown option $1"
            show_help
            exit 1
            ;;
    esac
done

# --platform uses the same syntax docker/buildx itself takes (e.g. linux/amd64,
# linux/arm64/v8). Building for a specific platform - as opposed to the
# native-runner-per-arch approach the GitHub workflow uses - needs buildx, so
# hand off entirely to the sibling script rather than growing this one.
if [[ -n "$PLATFORM" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    exec "$SCRIPT_DIR/coble-platform.sh" "${ORIGINAL_ARGS[@]}"
fi

# Validate required arguments
if [[ -z "$INPUT_RECIPE" ]]; then
    echo "Error: --recipe is required"
    show_help
    exit 1
fi

if [[ ! -f "$INPUT_RECIPE" ]]; then
    echo "Error: Recipe file not found: $INPUT_RECIPE"
    exit 1
fi

# If --env wasn't given explicitly, look for a "coble: - environment: NAME" entry
# in the recipe itself - same fallback coble-recipise.sh applies internally, but
# needed here too since ENV_NAME drives image/file naming before the recipe is
# ever parsed by coble-recipise.sh.
if [[ -z "$ENV_NAME" ]]; then
    scan_section=""
    while IFS= read -r scan_line; do
        scan_line="$(echo -e "${scan_line}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        if [[ "$scan_line" == "coble:"* ]]; then
            scan_section="coble"
        elif [[ -z "$scan_line" || "$scan_line" =~ ^([a-zA-Z0-9_-]+):$ ]]; then
            scan_section=""
        elif [[ "$scan_section" == "coble" && "$scan_line" == "-"* ]]; then
            scan_entry="${scan_line#- }"
            if [[ "$scan_entry" == "environment:"* ]]; then
                coble_env_name="$(echo "${scan_entry#environment:}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
                if [[ -n "$coble_env_name" ]]; then
                    echo "[coble-docker] Using environment name '$coble_env_name' from recipe's coble: section"
                    ENV_NAME="$coble_env_name"
                fi
            fi
        fi
    done < "$INPUT_RECIPE"
fi

if [[ -z "$ENV_NAME" ]]; then
    echo "Error: --env is required"
    show_help
    exit 1
fi

if [[ -z "$VAL_FILE" ]]; then
    echo "No validate file entered, skipping validation step"
else
    if [[ ! -f "$VAL_FILE" ]]; then
        echo "Error: Validate file not found: $VAL_FILE"
        exit 1
    fi
fi

if [[ -z "$IMAGE_NAME" ]]; then
    IMAGE_NAME="cbl-${ENV_NAME}"
fi

# make file names
# an image name can have a registry and a tag, eg ghcr.io/me/coble:test, which cannot be a file name
SINGULARITY_SIF="$(echo "${IMAGE_NAME##*/}" | tr ':' '-').sif"
# same directory as this script/code/Dockerfile
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/coble-container-files.sh"
RESULTS_DIR="$(dirname "$INPUT_RECIPE")"
LOCALDOCKERFILE="${RESULTS_DIR}/${ENV_NAME}.Dockerfile"
DOCKERLOGFILE="${RESULTS_DIR}/${ENV_NAME}_docker_build.log"
LOCALDEFFILE="${RESULTS_DIR}/${ENV_NAME}.def"
SINGULARITYLOGFILE="${RESULTS_DIR}/${ENV_NAME}_singularity_build.log"
# The default is the version of this coble, or main if it is run from a github checkout.
# "main" is whatever is on main when the container is built, a tag or SHA is used as-is, and
# "local" is handled by staging this checkout into the build context just before the build below.
if [[ -z "$CODE_SOURCE" ]]; then
    CODE_SOURCE=$(default_code_source)
fi
echo "[coble-container] COBLE version used inside the container: $CODE_SOURCE"
STAGE_DIR=".coble-local-src-stage"

# Only files in the current folder can be copied into a container, so copy the local coble scripts here first
if [[ "$CODE_SOURCE" == "local" && "$DRY_RUN" == false ]]; then
    echo "[coble-container] --code-source local (debug/dev only): using the coble scripts from $SCRIPT_DIR"
    rm -rf "$STAGE_DIR"
    trap 'rm -rf "$STAGE_DIR"' EXIT
    mkdir -p "$STAGE_DIR/code"
    cp -r "$SCRIPT_DIR"/. "$STAGE_DIR/code"/
fi

### Docker #######################

if [[ $containers == *"docker"* ]]; then

    echo "[coble-docker] Building Docker image $IMAGE_NAME from $LOCALDOCKERFILE"
    # The Dockerfile is written next to the recipe for reproducibility, and is the file that gets built
    {
        echo "# syntax=docker/dockerfile:1"
        echo "# This Dockerfile was generated by coble $(date '+%Y-%m-%d %H:%M:%S') by $(whoami)"
        echo "# To build it again, run this from the same folder as before, with GITHUB_PAT set if you have one:"
        echo "#   docker build --secret id=github_pat,env=GITHUB_PAT -f $LOCALDOCKERFILE -t $IMAGE_NAME ."
        write_container_file docker "$LOCALDOCKERFILE.tmp"
        cat "$LOCALDOCKERFILE.tmp"
    } > "$LOCALDOCKERFILE"
    rm -f "$LOCALDOCKERFILE.tmp"

fi

if [[ $containers == *"docker"* && "$DRY_RUN" == true ]]; then
    echo "[coble-docker] DRY RUN: The Dockerfile that would be built is $LOCALDOCKERFILE"
elif [[ $containers == *"docker"* ]]; then
    # pass the token as a build secret so it is never stored in the image
    export DOCKER_BUILDKIT=1
    PAT_SECRET=()
    if [[ -n "$GITHUB_PAT" ]]; then
        PAT_SECRET=(--secret id=github_pat,env=GITHUB_PAT)
    fi
    docker build -f "$LOCALDOCKERFILE" "${PAT_SECRET[@]}" --no-cache -t "$IMAGE_NAME" . 2>&1 | tee "$DOCKERLOGFILE"
    BUILD_EXIT_CODE=${PIPESTATUS[0]}
    if [[ $BUILD_EXIT_CODE -ne 0 ]]; then
        echo "[coble-docker] ERROR: Docker build failed with exit code $BUILD_EXIT_CODE, see $DOCKERLOGFILE"
        exit 1
    fi

    # Verify image was created successfully
    if ! docker inspect "$IMAGE_NAME" &> /dev/null; then
        echo "[coble-docker] ERROR: Docker image $IMAGE_NAME was not created or cannot be inspected"
        exit 1
    fi

    # Display image creation time and size for verification
    IMAGE_INFO=$(docker inspect "$IMAGE_NAME" --format='Created: {{.Created}}, Size: {{.Size}} bytes')
    echo "[coble-docker] ✓ Docker image created successfully"
    echo "[coble-docker] $IMAGE_INFO"

    echo "[coble-docker] Docker build complete at image $IMAGE_NAME"

    echo "[coble-docker] To run use:"
    echo ""
    echo "docker run --rm -it -v .:/workspace -w /workspace $IMAGE_NAME"
    echo ""

fi

### Singularity #######################
if [[ $containers == *"singularity"* || $containers == *"apptainer"* ]]; then
    sing_app="singularity"
    if [[ $containers == *"apptainer"* ]]; then
        sing_app="apptainer"
    fi

    echo "[coble-$sing_app] Building $sing_app image $SINGULARITY_SIF from $LOCALDEFFILE"
    write_container_file singularity "$LOCALDEFFILE"
    if [[ "$DRY_RUN" == true ]]; then
        echo "[coble-$sing_app] DRY RUN: The definition file that would be built is $LOCALDEFFILE"
        exit 0
    fi

    build_args=()
    if [[ $(id -u) -ne 0 ]]; then
        build_args+=(--fakeroot)
    fi
    # the definition file is saved in the image, so the token is passed as a temporary file instead
    if [[ -n "$GITHUB_PAT" ]]; then
        PAT_FILE="$(mktemp)"
        trap 'rm -rf "$STAGE_DIR" "$PAT_FILE"' EXIT
        echo "$GITHUB_PAT" > "$PAT_FILE"
        build_args+=(--bind "$PAT_FILE:/run/secrets/github_pat")
    fi

    rm -f "$SINGULARITY_SIF"
    $sing_app build "${build_args[@]}" "$SINGULARITY_SIF" "$LOCALDEFFILE" 2>&1 | tee "$SINGULARITYLOGFILE"
    BUILD_EXIT_CODE=${PIPESTATUS[0]}
    if [[ $BUILD_EXIT_CODE -ne 0 || ! -f "$SINGULARITY_SIF" ]]; then
        echo "[coble-$sing_app] ERROR: $sing_app build failed with exit code $BUILD_EXIT_CODE, see $SINGULARITYLOGFILE"
        exit 1
    fi
    echo "[coble-$sing_app] ✓ Image created successfully at $SINGULARITY_SIF"
    echo "[coble-$sing_app] To run use:"
    echo ""
    echo "$sing_app shell $SINGULARITY_SIF"
    echo ""
fi
