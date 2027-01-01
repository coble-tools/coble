#####################################################
# COBLE:Reproducible environment: BASIC, (c) ICR 2026
#####################################################
# This template demonstrates the possible features along with the defaults
#####################################################
coble:
  - environment: This is just a descriptive field but `capture` saves the end name
channels: # note the reverse order of priority
  - bioconda
  - conda-forge
languages:
  - python=3.13.1@conda-forge # you need 1 or both or neither
  - r-base=4.3.1@conda-forge #  you must choose a version for them
flags:
  - dependencies: NA # NA / true / false - NA+true - required dependencies only, false - all dependencies, true means also suggested
  - compile: system=false # some common system tools e.g. devtools BiocManager, remotes
  - compile: tools=false # false / 13.1 / true  - installs defaults or specified versions of common libs
  - compile: paths=true # true / false - adds compile tool paths only to conda env (not needed if you have the above)
  - network-viz: false # true / false - installs R packages for network visualisation of R package dependencies
  - export: VAR1=VALUE1 # sets environment variables within the conda env
  # Use one thread for maths libraries, so that results are easier to repeat.
  # Raise these numbers, or delete the lines, if your analysis is too slow.
  - export: OMP_NUM_THREADS=1
  - export: OPENBLAS_NUM_THREADS=1
  - export: MKL_NUM_THREADS=1
  - updates: false # false / true = --no-update-deps / --update-deps or a specific flag string such as "--freeze-installed"
  - ncpus: 4 # number of cpus to use for r package installs
  - cran-repo: https://packagemanager.posit.co/cran/2020-04-01 # dated cran repo to ensure reproducibility of r package installs
conda:
  - pandas
r-conda:
  - data.table
bioc-package:
  - snow
bioc-conda:
  - biobase
r-package:
  - generics
pip:
  - scanoramaCT
  - https://github.com/coble-tools/gitalma.git
r-url:
  - https://github.com/tidyverse/magrittr/archive/refs/heads/main.zip
bash:
  - ls -la
r-github:
  - deepayan/lattice