[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.19233617.svg)](https://doi.org/10.5281/zenodo.19233617)
[![Conda Version](https://img.shields.io/conda/vn/rachelsa/coble?label=coble)](https://anaconda.org/rachelsa/coble)
[![Pytest Public](https://github.com/coble-tools/coble/actions/workflows/pytest_pub.yml/badge.svg)](https://github.com/coble-tools/coble/actions/workflows/pytest_pub.yml)
[![Pytest Work](https://github.com/coble-tools/coble/actions/workflows/pytest_work.yml/badge.svg)](https://github.com/coble-tools/coble/actions/workflows/pytest_work.yml)
[![Multi-platform Build](https://github.com/coble-tools/coble/actions/workflows/multi_build.yml/badge.svg)](https://github.com/coble-tools/coble/actions/workflows/multi_build.yml)

# COBLE
`COBLE - COnda BuiLdEr: Build and manage conda environments`  
Created by the Breast Cancer Data Science Group and the RSE team at the ICR.  
*Contacts: Rachel Alcraft, Syed Haider*

---

Documentation:
- **The main documentation site:** [coble-tools.github.io/coble](https://coble-tools.github.io/coble/)  

For documentation on the GitHub repo: GitHub 
- GitHub repo: [coble-tools/coble](https://github.com/coble-tools/coble)
- GitHub Issues: [coble/issues](https://github.com/coble-tools/coble/issues)
---

## Contributions and Feedback
We welcome feedback, suggestions, bug reports, pull requests and support requests in our GitHub issues:  [coble/issues](https://github.com/coble-tools/coble/issues).  
We welcome submissions for community containers as per [guidelines below](#community-containers)  

## Installation

Installation can be via conda or github.  

### Conda Installation
```bash
conda install rachelsa::coble
coble -h
```
When installed through conda the utility and all the scripts are in the path so you can refer to it as `coble` wherever you are.

### Github installation
```bash
git clone git@github.com:coble-tools/coble.git
coble/code/coble -h
```
You need to add the location `...coble/code` to the path or refer to the coble utility script by full or relative path.

## Community Containers
The community images are available for docker and singularity. First pull the image (you only need to do this once), and then you can run the image as a bash terminal with the environment ready activated.
An example is given here for papers-DESEq2, setting it as an environment variable to make it easy to re-use.
```bash
# Docker
COBLE_IMAGE=coble-papers-deseq2
docker pull \
ghcr.io/coble-tools/$COBLE_IMAGE:latest

docker run --rm -it -v .:/workspace -w /workspace \
ghcr.io/coble-tools/$COBLE_IMAGE:latest

# Singularity
singularity pull \
$COBLE_IMAGE.sif \
oras://ghcr.io/coble-tools/$COBLE_IMAGE-sif:latest

singularity shell \
$COBLE_IMAGE.sif
```

Packages ending in `-sif` are Singularity images for Intel/AMD, and `-sif-arm64` are for ARM clusters.

Further information is here: [Coble Community Containers](https://coble-tools.github.io/coble/containers/community/)

## Functionality Overview
Full documentation is given at: [coble-tools.github.io/coble](https://coble-tools.github.io/coble/)  
An overview of the main functions, using an environment called `codex`:

### To create environments
```bash
# Conda is the default
coble build --recipe my-recipe.cbl --env codex
# Or for docker and singularity images
coble build --recipe my-recipe.cbl --env codex --containers docker,singularity
```

### To use environments
#### Conda
```bash
# Activate
conda activate codex
# Check the creation details (time, person, recipe)
coble me
# Check the validation if implemented
coble validate
```
#### Docker and Singularity (from the local build)
The containers have the environment ready activated when they load. Docker should have a working directory mapped to /workspace.
```bash
# Docker
docker run --rm -it \
-v .:/workspace -w /workspace \
cbl-codex
# Singularity
singularity shell cbl-codex.sif
```
### To recreate environments
For conda: the build will have created a file  `codex_export.cbl` with the versioned files:
```bash
coble build --recipe codex_export.cbl --env codex-mirror
```
For docker and singularity: the build will have created `codex.Dockerfile` and `codex.def` next to the recipe, with every step that was run, which can be built again. Or of course the images can be used directly as above. See [Building Containers](https://coble-tools.github.io/coble/containers/building/).  

## Developers Guide
For Developers of COBLE please refer to this guide: [DEV Guide](docs/DEV.md)  

## Licence
COBLE is free software, licensed under the GNU General Public License, version 3 or (at your option) any later version (GPL-3.0-or-later). See [LICENSE](LICENSE).
