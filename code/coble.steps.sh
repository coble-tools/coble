# The steps shared by the Docker and Singularity builds, edit them here only.
# coble pastes them into NAME.Dockerfile and NAME.def, after setting BUILD_TAG, CODE_SOURCE and SKIP_ERRORS.
# Every "export NAME=value" line is also set when the finished container runs.
set -e
HOME=/root
mkdir -p /app
cd /app

export DEBIAN_FRONTEND=noninteractive
export CONDA_DIR=/opt/conda
export PATH=$CONDA_DIR/bin:$PATH

apt-get update
apt-get install -y --no-install-recommends wget ca-certificates
rm -rf /var/lib/apt/lists/*

# Miniconda, uname gives x86_64 or aarch64
wget --quiet "https://repo.anaconda.com/miniconda/Miniconda3-py312_24.9.2-0-Linux-$(uname -m).sh" -O /tmp/miniconda.sh
bash /tmp/miniconda.sh -b -p $CONDA_DIR
rm /tmp/miniconda.sh
conda clean -afy
conda init bash
ln -sf /opt/conda/etc/profile.d/conda.sh /etc/profile.d/conda.sh
export BASH_ENV=/opt/conda/etc/profile.d/conda.sh
source $BASH_ENV

export CONDA_VERBOSITY=2
export COBLE_VARIANT=${BUILD_TAG}
export CODE_SOURCE=${CODE_SOURCE}

# Set timeouts
conda config --set remote_read_timeout_secs 180
conda config --set remote_connect_timeout_secs 60
conda config --set remote_max_retries 10
conda config --set path_conflict clobber
conda config --set changeps1 true

# Ensure all channels cleaned out we only want to add ones we want
conda config --system --remove-key channels 2>/dev/null || true

# Update conda to latest version
conda update -n base -c defaults conda -y
conda clean -afy
rm -rf /opt/conda/pkgs/* ~/.cache/pip/*

# Configure timezone to prevent interactive prompts during apt-get
export TZ=Europe/London

apt-get -o Acquire::Retries=3 update
apt-get install -y --no-install-recommends \
    curl \
    git \
    wget \
    ca-certificates \
    build-essential \
    gfortran \
    default-jdk-headless \
    libc6-dev \
    libglpk-dev \
    libxml2-dev \
    libgmp-dev \
    graphviz \
    unzip
rm -rf /var/lib/apt/lists/* /var/cache/apt/*
apt-get clean

export MAMBA_NO_BANNER=1
# for v8 builds
export DOWNLOAD_STATIC_LIBV8=1

# The token is only here while the image is built, it is not saved in it
GITHUB_PAT="$(cat /run/secrets/github_pat 2>/dev/null || true)"
if [ -n "$GITHUB_PAT" ]; then
    export GITHUB_PAT
fi

# Install coble: already copied in for --code-source local, otherwise from GitHub
mkdir -p recipe validate workspace
if [ -d /app/coble/code ]; then
    echo "Using local COBLE source (debug/dev mode)..."
else
    echo "Cloning COBLE from GitHub..."
    git clone "https://${GITHUB_PAT:+$GITHUB_PAT@}github.com/coble-tools/coble.git" /app/coble
    git -C /app/coble checkout "$CODE_SOURCE"
    rm -rf /app/coble/.git
fi

echo "notify_outdated_conda: false" > /app/.condarc
echo "channel_priority: flexible" >> /app/.condarc
export CONDARC=/app/.condarc

MULTIARCH=$(dpkg-architecture -qDEB_HOST_MULTIARCH)
ln -sf /usr/include/$MULTIARCH/bits /usr/include/bits
ln -sf /usr/include/$MULTIARCH/gnu /usr/include/gnu
ln -sf /usr/include/$MULTIARCH/sys /usr/include/sys
ln -sf /usr/lib/$MULTIARCH /usr/lib/multiarch-lib

######################### COBLE ##########################################################
# validate is optional, as it is for conda
coble_args=()
if [ -f /app/validate.sh ]; then
    coble_args+=(--validate /app/validate.sh)
fi
if [ "$SKIP_ERRORS" = "true" ]; then
    coble_args+=(--skip-errors)
fi
bash /app/coble/code/coble build --recipe "/app/recipe/$BUILD_TAG.cbl" --env "$BUILD_TAG" --val-folder /app/validate "${coble_args[@]}"
##########################################################################################

if [ -d "/opt/conda/envs/$BUILD_TAG/lib/R/etc" ]; then
    echo 'R_LIBS_USER=""' >> "/opt/conda/envs/$BUILD_TAG/lib/R/etc/Renviron.site"
fi
export PYTHONNOUSERSITE=1

# Activate the environment when a Docker shell starts
echo "conda activate $BUILD_TAG" >> /root/.bashrc
echo "cat /etc/motd" >> /root/.bashrc
echo "cat /etc/motd" >> /etc/skel/.bashrc

# Activate the environment when Singularity starts, also if a Docker image is converted by hand
mkdir -p /.singularity.d/env
cat > /.singularity.d/env/99-conda.sh <<COBLE_ACTIVATE
#!/bin/bash
unset -f conda 2>/dev/null || true
unset CONDA_EXE CONDA_PYTHON_EXE CONDA_SHLVL 2>/dev/null || true
PATH="/opt/conda/bin:\$PATH"
export PATH
. /opt/conda/etc/profile.d/conda.sh
conda activate $BUILD_TAG 2>/dev/null || true
if [ -t 1 ] && [ "\$PS1" ] && [ -f /etc/motd ]; then cat /etc/motd; fi
COBLE_ACTIVATE
chmod +x /.singularity.d/env/99-conda.sh

conda clean -afy
rm -rf /opt/conda/pkgs/* /root/.cache/pip/*

# Message of the day
cat > /etc/motd <<'COBLE_MOTD'
╔══════════════════════════════════════════════════════════════╗
║        COBLE Container                                       ║
║        (c) ICR 2026 RSE and BCDS                             ║
║        For help, see:                                        ║
║        - https://coble-tools.github.io/coble/                ║
║        - https://github.com/coble-tools/coble/issues         ║
╚══════════════════════════════════════════════════════════════╝
COBLE_MOTD
