FROM ubuntu:24.04
LABEL org.opencontainers.image.title="tb8704f-build" \
      org.opencontainers.image.description="Build environment for mainline Linux on the Lenovo TB-8704F" \
      org.opencontainers.image.source="https://github.com/SnisLab/tb8704f-build" \
      org.opencontainers.image.licenses="GPL-2.0-only"
ENV DEBIAN_FRONTEND=noninteractive TZ=Etc/UTC
RUN apt-get update && apt-get install -y --no-install-recommends \
      bc bison build-essential ca-certificates ccache cpio curl device-tree-compiler flex \
      gcc-aarch64-linux-gnu git kmod libelf-dev libncurses-dev libssl-dev lz4 openssl pahole \
      python3 rsync u-boot-tools unzip wget xz-utils zip \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /workspace
