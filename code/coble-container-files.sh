#!/usr/bin/env bash
# Writes NAME.Dockerfile and NAME.def from the templates, used by coble-container.sh and coble-platform.sh
# It uses their variables: ENV_NAME, INPUT_RECIPE, VAL_FILE, VAL_FOLDER, CODE_SOURCE, SKIP_ERRORS, UBUNTU, SCRIPT_DIR, STAGE_DIR

# write_container_file docker|singularity OUTPUT
write_container_file() {
    local kind="$1" output="$2" line
    local template="$SCRIPT_DIR/coble.Dockerfile" copy="COPY " setting="ENV "
    if [[ "$kind" == "singularity" ]]; then
        template="$SCRIPT_DIR/coble.def"
        copy="    "
        setting="    export "
    fi

    while IFS= read -r line; do
        if [[ "$line" == "### COBLE FILES ###" ]]; then
            echo "${copy}$INPUT_RECIPE /app/recipe/$ENV_NAME.cbl"
            if [[ -n "$VAL_FILE" ]]; then echo "${copy}$VAL_FILE /app/validate.sh"; fi
            if [[ -n "$VAL_FOLDER" ]]; then echo "${copy}${VAL_FOLDER%/} /app/validate"; fi
            if [[ "$CODE_SOURCE" == "local" ]]; then echo "${copy}$STAGE_DIR/code /app/coble/code"; fi
        elif [[ "$line" == "### COBLE STEPS ###" ]]; then
            echo "BUILD_TAG=$ENV_NAME"
            echo "CODE_SOURCE=$CODE_SOURCE"
            echo "SKIP_ERRORS=$SKIP_ERRORS"
            cat "$SCRIPT_DIR/coble.steps.sh"
        elif [[ "$line" == "### COBLE SETTINGS ###" ]]; then
            sed -n "s/^export \([A-Z0-9_]*=\)/${setting}\1/p" "$SCRIPT_DIR/coble.steps.sh" | sed -e "s|\${BUILD_TAG}|$ENV_NAME|" -e "s|\${CODE_SOURCE}|$CODE_SOURCE|"
        else
            line="${line//\$\{BUILD_TAG\}/$ENV_NAME}"
            echo "${line//\$\{UBUNTU_VERSION\}/$UBUNTU}"
        fi
    done < "$template" > "$output"
}

# the release tag of this coble, so the container is built with the same version
default_code_source() {
    if [[ "$(basename "$SCRIPT_DIR")" == "code" ]]; then
        echo "main"
    else
        echo "v$(sed -n 's/^VERSION="\(.*\)"/\1/p' "$SCRIPT_DIR/coble")"
    fi
}
