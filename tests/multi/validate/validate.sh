#!/usr/bin/env bash
set -e
Rscript -e 'stopifnot(getRversion() == "4.4.2"); library(praise); cat("R ok\n")'
python -c 'import sys; assert sys.version_info[:2] == (3, 12); print("python ok")'
extra.sh
echo "multi validated"
