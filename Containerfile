# Build context: makes the scripts, settings.env and system_files/ available to build.sh without
# copying them into the final image. Only the chosen flavor's folder is included, as /flavor.
FROM scratch AS ctx
ARG FLAVOR
COPY build.sh settings.env cosign.pub cosign-policy.sh /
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

# The newest release (vX.Y.Z tag), not main: released code, and the version it reports is exact.
# Compiling takes about 14 minutes, so the result is kept in a build cache (/cache, on the build
# machine's disk, never in an image) and reused until a new release is out, or until it no longer
# starts with the current libraries (bootc --version fails). GitHub's runners start empty.
RUN --mount=type=cache,id=lyd-bootc,sharing=locked,dst=/cache \
    tag=$(git ls-remote --tags --refs --sort=-v:refname https://github.com/bootc-dev/bootc.git 'v*' | \
        grep -oE 'refs/tags/v[0-9]+\.[0-9]+\.[0-9]+$' | head -1 | cut -d/ -f3) && \
    { [ -n "$tag" ] || { echo "Could not look up bootc's newest release" >&2; exit 1; }; } && \
    if "/cache/$tag/usr/bin/bootc" --version 2>/dev/null; then \
        echo "bootc $tag from the build cache"; \
    else \
        echo "bootc $tag: compiling" && rm -rf /cache/new && \
        git clone --depth 1 --branch "$tag" https://github.com/bootc-dev/bootc.git /build/bootc && \
        make -C /build/bootc bin install install-ostree-hooks DESTDIR=/cache/new \
            CARGO_OPTIONS="--no-default-features --features install-to-disk" && \
        rm -rf "/cache/$tag" && \
        mv /cache/new "/cache/$tag"; \
    fi && \
    cp -a "/cache/$tag" /output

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
