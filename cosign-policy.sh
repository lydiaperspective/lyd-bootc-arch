#!/bin/bash
set -euo pipefail

# Scope verification to project repositories. Preserve unrelated policies.
root=$1
policy=$2
shift 2
(($#)) || { echo "cosign-policy.sh: no flavors given" >&2; exit 1; }

# The public key, next to this script in the repo
keypath=/usr/share/pki/containers/$IMAGE_NAME.pub
install -Dm644 "$(dirname "$(realpath "$0")")/cosign.pub" "$root$keypath"

owner=${GITHUB_REPO%%/*}
ghcr="ghcr.io/${owner,,}"
scopes=()
for flavor in "$@"; do
    scopes+=("$ghcr/${IMAGE_NAME,,}-$flavor")
    if [[ -n "$REGISTRY" && "${REGISTRY,,}" != "$ghcr" ]]; then
        scopes+=("$REGISTRY/$IMAGE_NAME-$flavor")
    fi
done

# matchRepository: cosign signs the repository and digest, not the tag (latest, a date)
json=$(cat /usr/share/containers/policy.json)
for scope in "${scopes[@]}"; do
    json=$(jq --arg scope "$scope" --arg key "$keypath" '.transports.docker[$scope] = [{
            type: "sigstoreSigned", keyPath: $key, signedIdentity: {type: "matchRepository"}}]' <<<"$json")
done
install -Dm644 /dev/stdin "$root$policy" <<<"$json"

# Without this, podman and bootc never look for cosign's signatures (sha256-<digest>.sig tags)
{
    echo "docker:"
    for scope in "${scopes[@]}"; do
        printf '  %s:\n    use-sigstore-attachments: true\n' "$scope"
    done
} | install -Dm644 /dev/stdin "$root/usr/share/containers/registries.d/$IMAGE_NAME.yaml"
