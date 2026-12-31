# Community Containers on GitHub

As part of the drive to make published publication environments more accessible, we include in our GitHub repo the facility to submit your own coble recipe and request a docker build to be publicly hosted on our GitHub community so it can be shared. We welcome pre-publication submissions, post-publication and common environment submissions.

The procedure for submitting a request for a docker build is here: [Submit your recipe](https://github.com/coble-tools/coble-community).

The packages for the community containers can be found here [COBLE Community Containers](https://github.com/orgs/coble-tools/packages?repo_name=coble-community).

Three examples of published environments are given here. They can be run with either docker or singularity, both examples given.

Each environment has its own packages, built from the same recipe. The end of the name says what it is:

| Package | What it is |
|---|---|
| `coble-<name>` | Docker, for Intel/AMD and ARM |
| `coble-<name>-sif` | Singularity, for Intel/AMD, which is most clusters |
| `coble-<name>-sif-arm64` | Singularity, for ARM clusters, where `uname -m` shows `aarch64` |

`latest` is the most recent build. Every build is also tagged with its date, such as `2026-12-31`. Some environments are only available for Intel/AMD.

GitHub shows a `docker pull` command on every package. For packages with `sif` in the name, use `singularity pull` as below instead.

Older images are in the original [coble](https://github.com/coble-tools/coble/pkgs/container/coble) package, with the environment as the tag, such as `coble:papers-deseq2`. These are Docker images, and can be converted for Singularity:
```bash
singularity build my-image.sif docker://ghcr.io/coble-tools/coble:papers-deseq2
```

## Bioinformatics
**Deseq2 paper**: https://link.springer.com/article/10.1186/s13059-014-0550-8
**Image name**: coble-papers-deseq2
```bash
# Docker
docker pull \
ghcr.io/coble-tools/coble-papers-deseq2:latest

docker run --rm -it -v .:/workspace -w /workspace \
ghcr.io/coble-tools/coble-papers-deseq2:latest

# Singularity
singularity pull \
coble-papers-deseq2.sif \
oras://ghcr.io/coble-tools/coble-papers-deseq2-sif:latest

singularity shell \
coble-papers-deseq2.sif
```

In this container, running “validate.sh” will run the initially published vignette to the first plot which will be produced in your working directory.

## Foundation-Model AI
**ProvGigaPath paper**: https://www.nature.com/articles/s41586-024-07441-w
**Image name**: coble-papers-provgigapath

This environment reproduces the dependencies specified in the original paper. This limits the container to amd64 (Linux/WSL) as PyTorch 2.0.0 has no linux-aarch64 conda builds and flash-attn 2.5.8 does not support CUDA architectures above sm119. Additional parameters are needed:
- `HF_TOKEN`: HuggingFace token is needed to access the model
- `HF_HOME`: A home directory needs to be specified for the model download
- A GPU flag needs to be passed in
Instructions for getting the HuggingFace token are described on the author’s repo: https://github.com/prov-gigapath/prov-gigapath?tab=readme-ov-file#model-download.

```bash
# Docker
# Docker
docker pull \
ghcr.io/coble-tools/coble-papers-provgigapath:latest

docker run --rm -it -v .:/workspace -w /workspace \
--gpus all -e HF_TOKEN -e HF_HOME \
ghcr.io/coble-tools/coble-papers-provgigapath:latest

# Singularity
singularity pull \
coble-papers-provgigapath.sif \
oras://ghcr.io/coble-tools/coble-papers-provgigapath-sif:latest

singularity shell --nv \
--env HF_TOKEN=$HF_TOKEN \
--env HF_HOME=$HF_HOME \
coble-papers-provgigapath.sif
```

In this container, running “validate.sh” will run code taken from the demo notebook published in June 2025 (converted to a script): https://github.com/prov-gigapath/prov-gigapath/blob/main/demo/run_gigapath.ipynb. Some amendments were made to detect hardware and fallback to CPU where hardware is not compatible in order to make the environment truly usable. This required a minor amendment to the pipeline code of the repo to allow CPU as a fallback (https://github.com/rachelicr/prov-gigapath/tree/fix/respect-device-parameter).

## An Economics/Politics example

Parliamentary voting dynamics, using data mining techniques on political data.
Publication: https://link.springer.com/article/10.1140/epjds/s13688-025-00609-y
Image name: coble-papers-basometro
```bash
# Docker
docker pull \
ghcr.io/coble-tools/coble-papers-basometro:latest

docker run --rm -it -v .:/workspace -w /workspace \
ghcr.io/coble-tools/coble-papers-basometro:latest

# Singularity
singularity pull \
coble-papers-basometro.sif \
oras://ghcr.io/coble-tools/coble-papers-basometro-sif:latest

singularity shell \
coble-papers-basometro.sif
```
The code repo has minor modifications (such as creating the required folders) - https://github.com/Yuri-Nassar/mat-basometro/compare/master...rachelicr:mat-basometro:master): the `validate.sh` gives instructions on how to run their example notebook in the Conda environment and runs a copy of the Jupyter notebook converted to a script.
