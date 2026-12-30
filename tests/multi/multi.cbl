#####################################################
# COBLE:Reproducible environment, (c) ICR 2026
# A small recipe for .github/workflows/multi_build.yml
#####################################################
coble:
  - environment: multi

channels:
  - bioconda
  - conda-forge

languages:
  - r-base=4.4.2
  - python=3.12

flags:
  - cran-repo: https://packagemanager.posit.co/cran/2025-04-10

conda:
  - tzdata

r-package:
  - praise
