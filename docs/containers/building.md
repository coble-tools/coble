# Building Docker and Singularity Containers

Pass `--containers` to `build` to choose what to build: any of `conda`, `docker`, `singularity` and `apptainer`, separated by commas. The default is `conda`. Docker and Singularity are built separately from the same recipe and the same steps, so either can be built without the other.

```bash
coble build --recipe config/basic.cbl \
--env my-env \
--containers docker,singularity
```
As many installations use [GitHub API authentication](https://github.com/settings/tokens), it is recommended to have a GITHUB_PAT environment variable set up. It will be automatically passed into the builds as a build secret to ensure API authentication where needed, and is not stored in the image. You can set this in your .bashrc in the usual way after creating the PAT in github from settings (see [Tokens](../coble/tokens.md)):
```text
export GITHUB_PAT="ghp_*******************************"
```

The results are the images, and a record next to your recipe of exactly how each one was built:
```
.
├── cbl-my-env.sif                      # the Singularity image, the Docker image is in your local Docker as cbl-my-env
└── my_recipe_folder/
    ├── basic.cbl
    ├── my-env.Dockerfile               # every step of the Docker build
    ├── my-env_docker_build.log
    ├── my-env.def                      # every step of the Singularity build
    └── my-env_singularity_build.log
```

If something you ask for is not installed, or Docker is not running, `COBLE` says so and stops before anything is built.

Once produced these images can be used directly on the local machine or shared as files. When they are run as bash terminals the environments are pre-activated. To run them as a command line terminal with the environments activated with the recommended parameters included to map current working directory to workspace:

```bash
# Docker:
docker run --rm -it \
-v .:/workspace -w /workspace \
cbl-my-env

# Singularity:
singularity shell cbl-my-env.sif
```

To move the Docker image to another machine, save it to a file and load it there:
```bash
docker save cbl-my-env -o cbl-my-env.tar
docker load -i cbl-my-env.tar
```

The conda environment is pre-activated and they look like this:

### Docker
![alt text](../imgs/docker.png)

### Singularity
![alt text](../imgs/singularity.png)

## How the images are built

The steps are in one file, `code/coble.steps.sh`. `COBLE` pastes them into a Dockerfile (from `code/coble.Dockerfile`) and a Singularity definition file (from `code/coble.def`), so both images are built in the same way. The `my-env.Dockerfile` and `my-env.def` next to your recipe are the files that were built, with every step written out in full. The command to build the Dockerfile again is at the top of it.

Two separate builds only have identical conda packages if the recipe pins them. To make sure, build the conda environment first, then build the images from its platform export, which has the exact builds and sha256 checksums:
```bash
coble build --recipe basic.cbl --env my-env
coble build --recipe basic_export_linux-64.cbl --env my-env --containers docker,singularity
```
The images use Ubuntu 22.04 unless you choose another version with `--ubuntu`. If the conda environment was built on a newer Linux, its export can include packages that need a newer glibc, and the image build stops with an error like `nothing provides __glibc >=2.39`. Choose a newer Ubuntu to match:
```bash
coble build --recipe basic_export_linux-64.cbl --env my-env --containers docker,singularity --ubuntu 24.04
```
Ubuntu 22.04 has glibc 2.35 and 24.04 has 2.39. `ldd --version` shows the version on your machine.

## Validate script

This is optional, as it is for conda. `--validate` copies a script into the environment as `validate.sh`:
```bash
coble build --recipe basic.cbl --env my-env --containers docker,singularity \
--validate validate/validate.sh

docker run --rm cbl-my-env bash -lic validate.sh
singularity exec cbl-my-env.sif validate.sh
```
If your script needs other files, put them in a folder and add `--val-folder`, such as `--val-folder validate`. They are copied into the environment's `bin` folder, so the script can find them at `$CONDA_PREFIX/bin/`.

Without `--validate`, the `validate:` section of the recipe is used if it has one.

## Singularity and Apptainer

- Use `singularity` or `apptainer`, whichever command you have.
- They only build on Linux, not on a Mac, and for the type of machine they run on.
- Building from a definition file needs permission. If you are not root, `COBLE` adds `--fakeroot`, but some clusters do not allow this. If yours does not, build the Docker image somewhere else and convert it.
- Large images need a lot of temporary space. Set `SINGULARITY_TMPDIR` or `APPTAINER_TMPDIR` to a folder with room if `/tmp` is small.
- The image is read-only, so a script cannot write files inside it. Write to your own folders instead.

To convert a Docker image by hand:
```bash
# from a registry
singularity build my-image.sif docker://ghcr.io/coble-tools/coble-papers-deseq2:latest
# from a saved file
singularity build cbl-my-env.sif docker-archive://cbl-my-env.tar
```

## Building for a specific platform, locally

The build above always builds for whatever platform the machine running it natively is. To build for a *different* platform locally - e.g. testing a `linux/arm64` image on an amd64 machine, or a `linux/amd64` image on Apple Silicon - pass `--platform` (using the same value docker/buildx itself takes):

```bash
coble build --recipe config/basic.cbl \
--env my-env \
--containers docker \
--platform linux/arm64
```

This switches to a `docker buildx build --platform ... --load` build instead of the normal one, so the resulting image lands straight in your local Docker daemon, ready to `docker run` immediately - no registry involved.

A few things that only apply to `--platform` builds:
- Only one platform at a time. Buildx's `--load` can't bring a multi-platform manifest into your local Docker daemon, so a comma-separated value like `linux/amd64,linux/arm64` is rejected outright.
- Singularity is never built here, even if you also pass `--containers docker,singularity` (it's ignored with a warning) - a `--platform` build is often for a different architecture, or even a different OS if you're on a Mac, than the machine actually running it, and there's no guarantee Singularity/Apptainer is present or usable there at all. Build Singularity images the normal way, without `--platform`, on a Linux host.
- You need Docker's buildx available (bundled with recent Docker Desktop/Engine) and emulation set up for the foreign architecture - QEMU on Linux, or Docker Desktop's own "Use Rosetta for x86_64/amd64 emulation" option on Apple Silicon, which is noticeably faster than QEMU there.
- This is a local, single-machine tool for testing - the community/CI builds (see [community.md](community.md)) don't use this path at all; they build each architecture natively via GitHub's own per-architecture runners instead.

## Which version of COBLE gets used inside the image

The container downloads its own copy of `coble` from GitHub during the build, for both Docker and Singularity. By default this is the same version as the `coble` you are running, so conda, Docker and Singularity environments are all built by the same code. The version is printed at the start of the build, and is in the saved Dockerfile or `.def`. To use a different one, set `--code-source`:

```bash
# Default: the same version as the coble you are running, eg v0.2.17
coble build --recipe config/basic.cbl --env my-env --containers docker

# A particular release or commit
coble build --recipe config/basic.cbl --env my-env --containers docker \
--code-source v0.2.17
```

- **A release tag or commit SHA** uses exactly that version, every time.
- **`main`** is whatever is on the `main` branch when the build runs, so the same command next week can produce a different image. This is the default only if you run `coble` from a GitHub checkout, which can be ahead of the last release.
- **`local`** is debug/dev only - it builds using the coble checkout on your own machine instead of cloning from GitHub, so you can test an in-progress change to the coble tool itself before it's pushed anywhere. Not used by the published community/CI builds, and there's no way to point it at some other local checkout - it always uses the one the `coble` command you're running lives in.