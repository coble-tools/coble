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

bioc-package:
  - BiocGenerics=0.52.0

r-github:
  - r-lib/prettyunits@8305a9a97d65bbbd6eb5902076bc2f3a701c43e9

pip:
  - humanize==4.17.0
