FROM ubuntu:${UBUNTU_VERSION}
LABEL org.opencontainers.image.version="${BUILD_TAG}" \
    org.opencontainers.image.title="coble-${BUILD_TAG}" \
    org.opencontainers.image.description="COBLE reproducible bioinformatics environment" \
    org.opencontainers.image.source="https://github.com/coble-tools/coble" \
    org.opencontainers.image.licenses="MIT"
WORKDIR /app

### COBLE FILES ###

RUN --mount=type=secret,id=github_pat <<'COBLE_STEPS'
#!/bin/bash
### COBLE STEPS ###
COBLE_STEPS

### COBLE SETTINGS ###

SHELL ["/bin/bash", "--login", "-c"]
CMD ["/bin/bash"]
