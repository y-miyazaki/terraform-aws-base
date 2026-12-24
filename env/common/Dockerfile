#--------------------------------------------------------------
# base build image
#--------------------------------------------------------------
# Go 1.27: no fixed EOL date; each Go major release is supported until two newer major releases exist. Check before upgrading: https://go.dev/doc/devel/release#policy
FROM mcr.microsoft.com/devcontainers/go:1.27@sha256:74f45fc4c2abe0de9a9acdb4225ffb3e58e6b28f9af2e209afaa8920a3d3b623
#--------------------------------------------------------------
# ARG
#--------------------------------------------------------------
# default
ARG TARGETARCH
ARG USER=vscode
ARG WORKDIR=/workspace

# version(base): https://github.com/jdx/mise/releases
ARG MISE_VERSION=v2026.12.10

#--------------------------------------------------------------
# ENV
#--------------------------------------------------------------
# go
ENV CGO_ENABLED=0
ENV GOOS=linux
ENV GOPATH=/go
ENV GOARCH=${TARGETARCH}

#--------------------------------------------------------------
# workdir
#--------------------------------------------------------------
RUN mkdir -p ${WORKDIR}
WORKDIR  ${WORKDIR}

#--------------------------------------------------------------
# for docker group access
#--------------------------------------------------------------
RUN groupadd -f docker && usermod -aG docker vscode

#--------------------------------------------------------------
# Install minimal apt/https tooling (avoid software-properties-common)
#--------------------------------------------------------------
# Remove problematic Yarn repository first
RUN rm -f /etc/apt/sources.list.d/yarn.list && \
    apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates \
    gnupg \
    dirmngr \
    lsb-release

#--------------------------------------------------------------
# Install dependent packages
#--------------------------------------------------------------
RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    make openssl git tar curl zip jq groff gcc bison python3 python3-dev python3-pip fish

# Install mise to a system-wide path so remoteUser=vscode can always resolve it
# The binary comes from the pinned release and is checked against that release's SHASUMS256.txt (no remote install script is run)
RUN case "${TARGETARCH}" in arm64 | aarch64) MISE_ARCH=arm64 ;; *) MISE_ARCH=x64 ;; esac && \
    MISE_ASSET="mise-${MISE_VERSION}-linux-${MISE_ARCH}" && \
    MISE_URL="https://github.com/jdx/mise/releases/download/${MISE_VERSION}" && \
    curl -fsSL "${MISE_URL}/${MISE_ASSET}" -o "/tmp/${MISE_ASSET}" && \
    curl -fsSL "${MISE_URL}/SHASUMS256.txt" -o /tmp/SHASUMS256.txt && \
    (cd /tmp && grep " \./${MISE_ASSET}\$" SHASUMS256.txt | sha256sum -c -) && \
    install -m 0755 "/tmp/${MISE_ASSET}" /usr/local/bin/mise && \
    rm -f "/tmp/${MISE_ASSET}" /tmp/SHASUMS256.txt && \
    /usr/local/bin/mise --version

#--------------------------------------------------------------
# AWS environment
#--------------------------------------------------------------
# NOTE: accepted: the Session Manager plugin is installed from the "latest" URL without a version pin or checksum check.
# Why: AWS documents only the "latest" download URL and publishes no checksum or versioned URL for the .deb, so it cannot be
# pinned or verified here without an out-of-band value that would go stale; this is a development container only.
# Revisit: when AWS documents a versioned URL with a checksum (then pin the version and verify it with sha256sum -c).
# Install Session Manager Plugin: choose package path by TARGETARCH
RUN if [ "${TARGETARCH}" = "arm64" ] || [ "${TARGETARCH}" = "aarch64" ]; then \
    SSM_ARCH=arm64; \
    else \
    # AWS uses '64bit' in the URL path for x86_64 packages
    SSM_ARCH=64bit; \
    fi && \
    curl -fsSL "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/ubuntu_${SSM_ARCH}/session-manager-plugin.deb" -o "session-manager-plugin.deb" && \
    dpkg -i session-manager-plugin.deb && \
    rm session-manager-plugin.deb

#--------------------------------------------------------------
# Fixed go owner
#--------------------------------------------------------------
RUN chown -R vscode:vscode /go

#--------------------------------------------------------------
# Clean up
#--------------------------------------------------------------
RUN rm -rf /tmp/tmp.* && \
    apt-get autoremove -y && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

ENTRYPOINT []
CMD []
