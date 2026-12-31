#!/usr/bin/env bash
# Lists every conda, R and pip package, to check that conda, docker and apptainer have the same ones
set -e -o pipefail
export LC_ALL=C
ls "$CONDA_PREFIX"/conda-meta/*.json | xargs -n1 basename | sed 's/^/conda /' | sort
Rscript -e 'd <- installed.packages(.Library, fields="RemoteSha"); sha <- ifelse(grepl("^[0-9a-f]{40}$", d[,"RemoteSha"]), d[,"RemoteSha"], ""); cat(paste("R", d[,"Package"], d[,"Version"], sha), sep="\n")' | sort
python -m pip list --format=freeze --disable-pip-version-check | sed 's/^/pip /' | sort
