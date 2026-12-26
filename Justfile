set dotenv-filename := "settings.env"
set dotenv-load
set unstable # for image() below

image_name := env("IMAGE_NAME")
github_repo := env("GITHUB_REPO")
image_desc := env("IMAGE_DESC")
default_tag := env("DEFAULT_TAG")
default_flavor := env("DEFAULT_FLAVOR")
registry := env("REGISTRY")
registry_insecure := env("REGISTRY_INSECURE")
vm_cid := "4242" # vsock address of the test VM

# Without a terminal, sudo asks for the password in a dialog
export SUDO_ASKPASS := env("SSH_ASKPASS", "")

# Each flavor's image is <name>-<flavor>, e.g. bootc-arch-kde
image(flavor) := image_name + "-" + flavor

# The installer ISO: just installer::iso (installer/justfile). Optional (mod?), so this
# Justfile still works in a copy of the repo without the installer/ folder
mod? installer

[private]
default:
    @just --list --unsorted

# Build a flavor (a folder in flavors/)
[group('Image')]
build flavor=default_flavor tag=default_tag:
    #!/usr/bin/env bash
    set -euo pipefail
    labels=()
    label() { labels+=(--label "org.opencontainers.image.$1=$2"); }
    if [[ -z "$(git status -s)" ]]; then
        sha=$(git rev-parse --short HEAD)
        repo="{{ github_repo }}"
        label documentation "https://raw.githubusercontent.com/$repo/$sha/README.md"
        label source "https://github.com/$repo/blob/$sha/Containerfile"
        label url "https://github.com/$repo/tree/$sha"
        label version "{{ tag }}.$(date +%Y%m%d)-$sha"
    fi
    label created "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    label description "{{ image_desc }}"
    label title "{{ image(flavor) }}"
    label vendor "{{ replace_regex(github_repo, '/.*', '') }}"
    # GitHub Actions sets GITHUB_TOKEN: the build uses it for the GitHub API (see build.sh)
    secrets=()
    if [[ -n "${GITHUB_TOKEN:-}" ]]; then
        secrets=(--secret id=github_token,env=GITHUB_TOKEN)
    fi
    podman build "${labels[@]}" "${secrets[@]}" --build-arg "FLAVOR={{ flavor }}" --pull=newer \
        --tag "{{ image(flavor) }}:{{ tag }}" --file Containerfile .

# Build without the cache, to get the newest packages and apps
[group('Image')]
build-fresh flavor=default_flavor tag=default_tag:
    BUILDAH_LAYERS=false {{ just_executable() }} build "{{ flavor }}" "{{ tag }}"

# Split the built image into small layers, so updates download less
[group('Image')]
rechunk flavor=default_flavor tag=default_tag:
    #!/usr/bin/env bash
    set -euo pipefail
    # localhost/: a bare name also matches a copy pulled from the registry, if this PC has one
    image="localhost/{{ image(flavor) }}:{{ tag }}"
    old_id=$(podman images -q --no-trunc "$image")
    # drydock shows what's new in an image from these two labels
    version=$(podman run --rm --network=none "$image" sh -c '. /etc/os-release; echo "$IMAGE_VERSION"')
    packages=$(podman run --rm --network=none "$image" sh -c 'pacman -Q; bootc --version' | gzip -9 | base64 -w0)
    export CHUNKAH_CONFIG_STR=$(podman inspect "$image")
    podman run --rm --log-driver=none --mount=type=image,src="$image",target=/chunkah \
        -e CHUNKAH_CONFIG_STR quay.io/coreos/chunkah:latest build \
        --verbose --compressed --max-layers 128 --prune /sysroot/ \
        --label ostree.commit- --label ostree.final-diffid- \
        --label "bootc-arch.image-version=$version" --label "bootc-arch.packages=$packages" \
        --tag "$image" | podman load
    # Remove the image from before rechunking, now untagged. Only that one: a prune would
    # also remove the cached bootc-builder stage, and the next build would compile bootc again.
    # Skipped if chunkah produced the exact same image (rechunking an already rechunked one).
    # Only cleanup, so it never fails the recipe: if the old image still has another tag or a
    # container, it stays, and a later push still runs.
    if [[ "$(podman images -q --no-trunc "$image")" != "$old_id" ]]; then
        podman rmi "$old_id" 2>/dev/null || echo "Kept the image from before rechunking ($old_id): still in use"
    fi

# Push the built image to the local registry, as latest and today's date
[group('Image')]
push flavor=default_flavor tag=default_tag:
    #!/usr/bin/env bash
    set -euo pipefail
    repo="{{ registry }}/{{ image(flavor) }}"
    test -s cosign.key || { echo "Signing requires cosign.key" >&2; exit 1; }
    digestfile=$(mktemp)
    trap 'rm -f "$digestfile"' EXIT
    tls={{ if registry_insecure == "true" { "false" } else { "true" } }}
    podman push --tls-verify="$tls" --format oci --digestfile "$digestfile" \
        "localhost/{{ image(flavor) }}:{{ tag }}" "$repo:$(date +%Y%m%d)"
    ref="$repo@$(cat "$digestfile")"
    flags=()
    [[ "$tls" == true ]] || flags=(--allow-http-registry --allow-insecure-registry)
    cosign sign -y --key cosign.key "${flags[@]}" "$ref"
    cosign verify --key cosign.pub "${flags[@]}" "$ref" >/dev/null
    skopeo copy --preserve-digests --src-tls-verify="$tls" --dest-tls-verify="$tls" \
        "docker://$ref" "docker://$repo:latest"

# Install the built image to bootable.img, for testing in a VM
[group('Virtual Machine')]
disk-image flavor=default_flavor tag=default_tag: (_root-image image(flavor) tag) && (_install image(flavor) tag "bootable.img")
    rm -rf bootable.img* bootable.qcow2
    fallocate -l 30G bootable.img

# Convert bootable.img to bootable.qcow2 for GNOME Boxes
[group('Virtual Machine')]
qcow2:
    qemu-img convert -p -O qcow2 bootable.img bootable.qcow2

# Boot bootable.img in a VM
[group('Virtual Machine')]
run-vm ram="6G":
    #!/usr/bin/env bash
    set -euo pipefail
    # SSH key only for this VM (gitignored)
    if [[ ! -f .vm-ssh/id_ed25519 ]]; then
        mkdir -p .vm-ssh
        ssh-keygen -q -t ed25519 -N "" -C "{{ image_name }}-vm" -f .vm-ssh/id_ed25519
    fi
    # Secure Boot off: systemd-boot in the image is unsigned
    systemd-vmspawn -M {{ image_name }} --console=gui --secure-boot=no --cpus=4 --ram={{ ram }} \
        --network-user-mode --vsock=yes --vsock-cid={{ vm_cid }} --pass-ssh-key=no \
        --set-credential=ssh.ephemeral-authorized_keys-all:"$(cat .vm-ssh/id_ed25519.pub)" \
        -i ./bootable.img

# SSH into the running VM as root, or run a command in it: just ssh 'cmd'
[group('Virtual Machine')]
[positional-arguments]
ssh *ARGS:
    ssh -i .vm-ssh/id_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@vsock/{{ vm_cid }} "$@"

# Make an install image for a real disk: a new file of the disk's exact size in bytes
[group('Install')]
install-image img size flavor=default_flavor tag=default_tag: (_root-image image(flavor) tag) && (_install image(flavor) tag img)
    @test ! -e "{{ img }}" || { echo "{{ img }} already exists; remove it first" >&2; exit 1; }
    truncate -s "{{ size }}" "{{ img }}"

# Copy the image to root's podman storage, where bootc install needs it.
# Must be an oci-archive: bootc can't install from docker-archive (composefs/composefs-rs#452).
[private]
_root-image image tag:
    #!/usr/bin/env bash
    set -euo pipefail
    image="localhost/{{ image }}:{{ tag }}"
    id=$(podman image inspect --format '{{{{.Id}}' "$image")
    sudo podman image exists "$id" || podman save --format oci-archive "$image" | sudo podman load
    sudo podman tag "$id" "$image" # the archive has no name; this also fails if the copy isn't this image
    sudo podman image prune --force

# Install the image to a disk file. The installed system updates from the registry in settings.env.
[private]
_install image tag img:
    sudo podman run --rm --privileged --pid=host --security-opt label=type:unconfined_t \
        -v /var/lib/containers:/var/lib/containers -v /dev:/dev \
        -v "$(dirname "$(realpath "{{ img }}")"):/data" \
        "localhost/{{ image }}:{{ tag }}" \
        bootc install to-disk --composefs-backend --bootloader systemd --filesystem btrfs --wipe \
        --via-loopback "/data/$(basename "{{ img }}")" \
        --target-imgref "{{ registry }}/{{ image }}:latest"

# Check the Justfile's syntax
[group('GitHub Actions')]
check:
    just --unstable --fmt --check -f Justfile

# A flavor's image name (the default flavor's if none is given)
[group('GitHub Actions')]
image_name flavor=default_flavor:
    @echo "{{ image(flavor) }}"

[group('GitHub Actions')]
generate-default-tag:
    @echo "{{ default_tag }}"

# List the tags to publish an image as
[group('GitHub Actions')]
generate-build-tags image=image(default_flavor) tag=default_tag:
    #!/usr/bin/env bash
    set -euo pipefail
    date=$(date +%Y%m%d)
    tags="$date {{ tag }} {{ tag }}-$date"
    if [[ -z "$(git status -s)" ]]; then
        sha=$(git rev-parse --short HEAD)
        tags="{{ tag }}-$sha {{ tag }}-$date-$sha $date-$sha $tags"
    fi
    echo "$tags"

# Replace an image's tags with new ones
[group('GitHub Actions')]
tag-images image=image(default_flavor) tag=default_tag tags="":
    #!/usr/bin/env bash
    set -euo pipefail
    # Before untagging: with no new tags the image would be left without any
    [[ "{{ tags }}" == *[![:space:]]* ]] || { echo "tag-images: no tags given" >&2; exit 1; }
    id=$(podman inspect --format '{{{{.Id}}' "{{ image }}:{{ tag }}")
    podman untag "$id"
    for tag in {{ tags }}; do
        podman tag "$id" "{{ image }}:$tag"
    done
