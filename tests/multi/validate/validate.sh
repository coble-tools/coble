#!/usr/bin/env bash
set -e
Rscript -e 'stopifnot(getRversion() == "4.4.2"); library(praise); library(BiocGenerics); library(prettyunits); cat("R ok\n")'
python -c 'import sys, humanize; assert sys.version_info[:2] == (3, 12); print("python ok")'
extra.sh
echo "multi validated"
