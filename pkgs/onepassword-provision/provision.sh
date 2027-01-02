vault=NixOS
host=$(hostname)
token_file=/etc/opnix-token
legacy_dir=/run/agenix

if ((EUID == 0)); then
  echo 'Run this as your own user, not with sudo' >&2
  exit 1
fi

items=(
  'OpenCode Go=opencode-api-key'
  'TinyFish=tinyfish-api-key'
)
case "$host" in
  orange)
    items+=(
      'Discord Webhook=discord-webhook'
      'Penpot=penpot-secret-key'
    )
    ;;
  citrus)
    items+=('Browser Control MCP=browser-control-mcp-secret')
    ;;
  *)
    echo "Unknown host: $host" >&2
    exit 1
    ;;
esac

unset OP_CONNECT_HOST OP_CONNECT_TOKEN OP_SERVICE_ACCOUNT_TOKEN
sudo -v

OP_CONFIG_DIR=$(mktemp -d)
export OP_CONFIG_DIR
cleanup() {
  op signout >/dev/null 2>&1 || true
  rm -rf -- "$OP_CONFIG_DIR"
}
trap cleanup EXIT

legacy_value() {
  local file="$legacy_dir/$1"
  if sudo test -s "$file"; then
    sudo cat "$file" | sed 's/^PENPOT_SECRET_KEY=//'
  fi
}

session=$(op account add --signin)
eval "$session"
unset session

vaults=$(op vault list --format json)
if ! jq -e --arg name "$vault" 'any(.[]; .name == $name)' <<<"$vaults" >/dev/null; then
  op vault create "$vault" >/dev/null
  echo "Created vault: $vault"
fi

titles=$(op item list --vault "$vault" --format json)
for entry in "${items[@]}"; do
  title=${entry%%=*}
  value=$(legacy_value "${entry#*=}")
  if jq -e --arg title "$title" 'any(.[]?; .title == $title)' <<<"$titles" >/dev/null; then
    stored=$(op read "op://$vault/$title/credential")
    if [[ -n "$value" && "$stored" != "$value" ]]; then
      echo "Kept the 1Password value, which differs from the one in use: $title"
    else
      echo "Already stored: $title"
    fi
    continue
  fi
  if [[ -z "$value" ]]; then
    read -rsp "Value for $title: " value
    echo
  fi
  if [[ -z "$value" ]]; then
    echo "No value for $title" >&2
    exit 1
  fi
  printf '%s' "$value" | jq -Rs --arg title "$title" '{
    title: $title,
    category: "API_CREDENTIAL",
    fields: [{id: "credential", type: "CONCEALED", label: "credential", value: .}]
  }' | op item create --vault "$vault" - >/dev/null
  echo "Stored: $title"
done

token=$(sudo cat "$token_file" 2>/dev/null || true)
if [[ -z "$token" ]] || ! OP_SERVICE_ACCOUNT_TOKEN=$token op vault get "$vault" >/dev/null 2>&1; then
  token=$(op service-account create "nixos-$host" --vault "$vault:read_items" --raw)
  echo "Created read-only service account: nixos-$host"
fi

for entry in "${items[@]}"; do
  OP_SERVICE_ACCOUNT_TOKEN=$token op read "op://$vault/${entry%%=*}/credential" >/dev/null
done

printf '%s' "$token" | sudo install -m 0600 -o root -g root /dev/stdin "$token_file"
echo "Ready: $host can read every item it needs"
