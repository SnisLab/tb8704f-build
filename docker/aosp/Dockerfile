# Build environment for Android 16 (LineageOS 23.x / PixelOS sixteen) for the TB-8704F.
FROM ubuntu:24.04
LABEL org.opencontainers.image.source=https://github.com/SnisLab/tb8704f-build \
      org.opencontainers.image.description="AOSP/LineageOS/PixelOS build environment for the Lenovo TB-8704F"
ENV DEBIAN_FRONTEND=noninteractive TZ=Etc/UTC LANG=C.UTF-8 USE_CCACHE=1 CCACHE_EXEC=/usr/bin/ccache
RUN apt-get update && apt-get install -y --no-install-recommends \
      bc bison build-essential ca-certificates ccache curl flex g++-multilib gcc-multilib git git-lfs \
      gnupg gperf imagemagick lib32readline-dev lib32z1-dev libelf-dev libssl-dev libxml2 libxml2-utils \
      lz4 lzop pngcrush python3 python-is-python3 rsync schedtool squashfs-tools xsltproc zip unzip \
      zlib1g-dev openssh-client procps file erofs-utils \
    && rm -rf /var/lib/apt/lists/* \
    && curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o /usr/local/bin/repo \
    && chmod a+rx /usr/local/bin/repo \
    && git config --system user.name "tb8704f builder" && git config --system user.email "builder@localhost" \
    && git config --system color.ui false
WORKDIR /src
