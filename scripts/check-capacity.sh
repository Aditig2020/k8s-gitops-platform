#!/usr/bin/env bash
# Asks Oracle, without creating anything, whether a free Arm server is available right now
# in your home region, for the two sizes the go-live guide uses.
# Uses the oci CLI and the API key in ~/.oci/config (see docs/go-live-oracle.md).
set -euo pipefail

die() { echo "$*" >&2; exit 1; }
command -v oci >/dev/null || die "Missing oci. See docs/setup-mac.md."
command -v jq >/dev/null || die "Missing jq. See docs/setup-mac.md."

# Hides a harmless SyntaxWarning that newer Python versions print from inside the oci CLI.
export PYTHONWARNINGS="${PYTHONWARNINGS:-ignore::SyntaxWarning}"

profile="${OCI_PROFILE:-DEFAULT}"
config="${OCI_CONFIG_FILE:-$HOME/.oci/config}"
[[ -f "$config" ]] || die "No $config yet. Do step 1 of docs/go-live-oracle.md first."

# The tenancy OCID from your profile in ~/.oci/config.
tenancy="$(awk -v p="[$profile]" '
  $0 == p { inside = 1; next }
  /^\[/   { inside = 0 }
  inside && $1 ~ /^tenancy/ { sub(/^[^=]*=[ \t]*/, ""); print; exit }' "$config")"
[[ "$tenancy" == ocid1.tenancy.* ]] || die "Could not read tenancy= from profile [$profile] in $config."

ads="$(oci iam availability-domain list --profile "$profile" -c "$tenancy" | jq -r '.data[].name')"
[[ -n "$ads" ]] || die "Oracle returned no availability domains. Check region= in $config is your home region."

printf '%-28s %-22s %-16s %s\n' "Availability domain" "Shape" "Size" "Status"
while IFS= read -r ad; do
  for row in "VM.Standard.A1.Flex 2 12" "VM.Standard.A1.Flex 1 6" "VM.Standard.E5.Flex 2 12" "VM.Standard.E4.Flex 2 12"; do
    read -r shape ocpus mem <<<"$row"
    shapes="[{\"instanceShape\":\"$shape\",\"instanceShapeConfig\":{\"ocpus\":$ocpus,\"memoryInGBs\":$mem}}]"
    status="$(oci compute compute-capacity-report create --profile "$profile" -c "$tenancy" \
      --availability-domain "$ad" --shape-availabilities "$shapes" \
      | jq -r '.data["shape-availabilities"][0]["availability-status"] // "UNKNOWN"')" || status="ERROR"
    printf '%-28s %-22s %-16s %s\n' "$ad" "$shape" "${ocpus} core, ${mem} GB" "$status"
  done
done <<<"$ads"

cat <<'TXT'

AVAILABLE means `make server` should work now with that shape and size (set shape, ocpus and
memory_gb in infra/oracle/terraform.tfvars to match). OUT_OF_HOST_CAPACITY means Oracle has no room yet.
VM.Standard.A1.Flex is the Always Free server. E5 and E4 are paid and run on Free Trial credits only
while the trial lasts (see "Use trial credits while Arm is full" in docs/go-live-oracle.md).
Free servers must be in your home region, so other regions can't be used for them.
TXT
