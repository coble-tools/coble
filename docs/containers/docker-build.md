# Build the basic template recipe in docker

## Build: basic

The coble utility can be called with `--containers docker,singularity` which builds both a docker and a singularity image (the default is conda but all 3 can be passed in).

**Recipe:** `config/basic.cbl`
**env** `my-env`
```bash
coble build --recipe config/basic.cbl --env my-env --containers docker,singularity
# optionally specify an ubuntu base version with --ubuntu 22.04
```
This outputs:
- `cbl-my-env` an image in your local docker
- `cbl-my-env.sif` a singularity image
- `config/my-env.Dockerfile` and `config/my-env.def`, the files they were built from

To run them as a command line terminal with the environments activated:
```bash
# Docker: 
docker run --rm -it cbl-my-env

# Singularity: run directly
singularity shell cbl-my-env.sif
```

To check the active conda environment and versions inside:
```bash
# Check conda environment
conda info --envs

# Check active environment
conda env list

# List packages in the active environment
conda list

# Check specific package version
conda list | grep <package-name>
```


---  

The Dockerfile and definition file can also be built by hand, from the same folder:
```bash
# Docker
docker build --secret id=github_pat,env=GITHUB_PAT -f config/my-env.Dockerfile -t cbl-my-env .

# Singularity
singularity build --fakeroot cbl-my-env.sif config/my-env.def
```

See [Building Containers](building.md) for more detail.
