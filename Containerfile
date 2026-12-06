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

# bootc isn't in the Arch repos, so build it from upstream git (same as bootcrew).
# Built without the selinux feature: Arch doesn't use SELinux and has no libselinux package.
FROM quay.io/archlinux/archlinux:latest AS bootc-builder

RUN pacman -Syu --noconfirm make git rust go-md2man ostree glibc pkgconf

# Built on disk, not in a tmpfs /tmp: the build is several GB, more than half the build
# server's RAM (the linker died with a bus error). This stage is thrown away anyway.
RUN git clone --depth 1 https://github.com/bootc-dev/bootc.git /build/bootc && \
    make -C /build/bootc bin install install-ostree-hooks DESTDIR=/output \
        CARGO_OPTIONS="--no-default-features --features install-to-disk"

FROM quay.io/archlinux/archlinux:latest

COPY --from=bootc-builder /output /

# The flavor's name, for the scripts (the image's name in os-release)
ARG FLAVOR

RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh

LABEL containers.bootc 1

# Verify the final image is a valid bootc image
RUN bootc container lint
