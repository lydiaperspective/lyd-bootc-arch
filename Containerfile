# Build context: makes the scripts, settings.env and system_files/ available to build.sh without
# copying them into the final image. Only the chosen flavor's folder is included, as /flavor.
FROM scratch AS ctx
ARG FLAVOR
COPY build.sh settings.env /
COPY base /base
COPY flavors/${FLAVOR} /flavor
COPY apps /apps
COPY finish /finish
COPY system_files /system_files
COPY patches /patches
COPY flatpak_groups /flatpak_groups

# bootc isn't in the Arch repos, so build it from upstream git (same as bootcrew).
# Built without the selinux feature: Arch doesn't use SELinux and has no libselinux package.
FROM quay.io/archlinux/archlinux:latest AS bootc-builder

RUN pacman -Syu --noconfirm make git rust go-md2man ostree glibc pkgconf

# Built on disk, not in a tmpfs /tmp: the build is several GB, more than half the build
# server's RAM (the linker died with a bus error). This stage is thrown away anyway.
RUN git clone --depth 1 https://github.com/bootc-dev/bootc.git /build/bootc && \
    make -C /build/bootc bin install install-ostree-hooks DESTDIR=/output \
        CARGO_OPTIONS="--no-default-features --features install-to-disk"

# Build the Cockpit bootc UI only for the server flavor. This is a static Cockpit
# module; Node/npm and the build toolchain stay in this throwaway stage.
# Pin the upstream commit so image builds are reproducible.
FROM quay.io/archlinux/archlinux:latest AS cockpit-bootc-builder
ARG FLAVOR
COPY --from=ctx /patches /patches
RUN mkdir -p /output && \
    if [ "$FLAVOR" = "server" ]; then \
        pacman -Syu --noconfirm git make nodejs npm gettext && \
        git init /build/cockpit-bootc && \
        git -C /build/cockpit-bootc remote add origin https://github.com/pbuchan-rh/cockpit-bootc.git && \
        git -C /build/cockpit-bootc fetch --depth 1 origin 5f94e5abed57376ddae26635d1511020199862b9 && \
        git -C /build/cockpit-bootc checkout --detach FETCH_HEAD && \
        git -C /build/cockpit-bootc apply /patches/cockpit-bootc-composefs.patch && \
        cd /build/cockpit-bootc && \
        npm ci && \
        NODE_ENV=production make install PREFIX=/usr DESTDIR=/output && \
        sed -i 's|/run/ostree-booted|/usr/bin/bootc|g' /output/usr/share/cockpit/bootc/manifest.json && \
        install -Dm644 LICENSE /output/usr/share/licenses/cockpit-bootc/LICENSE; \
    fi

FROM quay.io/archlinux/archlinux:latest

COPY --from=bootc-builder /output /
COPY --from=cockpit-bootc-builder /output /

# The flavor's name, for the scripts (the image's name in os-release)
ARG FLAVOR

# github_token is optional: the GitHub Actions build passes its token so the GitHub API calls in
# the scripts don't hit the limit for anonymous requests. A secret never ends up in the image.
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=tmpfs,dst=/tmp \
    --mount=type=secret,id=github_token \
    /ctx/build.sh

LABEL containers.bootc 1

# Verify the final image is a valid bootc image
RUN bootc container lint
