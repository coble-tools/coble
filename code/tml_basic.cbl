#####################################################
# COBLE:Reproducible environment: BASIC, (c) ICR 2026
#####################################################
coble:
  - environment: coble-env-basic
channels:
# note the reverse order of priority
  - defaults
  - r
  - bioconda
  - conda-forge
languages:
  - python=3.13.1@conda-forge
  - r-base=4.3.1@conda-forge
flags:
  - dependencies: NA
  - compile: system=False
  - compile: tools=13.1  
  # Use one thread for maths libraries, so that results are easier to repeat.
  # Raise these numbers, or delete the lines, if your analysis is too slow.
  - export: OMP_NUM_THREADS=1
  - export: OPENBLAS_NUM_THREADS=1
  - export: MKL_NUM_THREADS=1
conda:
  - pandas
r-conda:  
  - ggplot2
bioc-conda:
  - fgsea
r-package:
  - dplyr