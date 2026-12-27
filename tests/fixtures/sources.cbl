#####################################################
# COBLE:Reproducible environment: SOURCES, (c) ICR 2026
# Small packages that are not from conda or CRAN
#####################################################
coble:
  - environment: coble-env-sources
channels:
  - conda-forge
languages:
  - r-base=4.4.1@conda-forge
  - python=3.11@conda-forge
flags:
  - cran-repo: https://packagemanager.posit.co/cran/2024-08-01
r-package:
  - abind=1.4-5
# here needs rprojroot, so the export must list rprojroot first
  - here
r-github:
  - rladies/praise
  - r-lib/pkgload/tests/testthat/testHelp@96ec0d347598dac5a5eda49302ba4476dfbf4991
r-url:
  - https://github.com/r-lib/prettyunits/archive/refs/tags/v1.2.0.tar.gz
# not the default Bioconductor release for this R, so the export must set it
bioc-package:
  - BiocVersion=3.19.1
  - BiocGenerics=0.50.0
pip:
  - git+https://github.com/pypa/sampleproject.git
bash:
  - python -m pip install https://files.pythonhosted.org/packages/b7/ce/149a00dd41f10bc29e5921b496af8b574d8413afcd5e30dfa0ed46c2cc5e/six-1.17.0-py2.py3-none-any.whl
