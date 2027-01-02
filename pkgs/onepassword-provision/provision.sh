vault=NixOS
host=$(hostname)
token_file=/etc/opnix-token
legacy_dir=/run/agenix
secrets_dir=/var/lib/opnix/secrets

if ((EUID == 0)); then
  echo 'Run this as your own user, not with sudo' >&2
  exit 1
fi

item_json() {
  jq -Rs --arg title "$1" --arg host "$2" '{
    title: $title,
    category: "API_CREDENTIAL",
    fields: [
      {id: "notesPlain", type: "STRING", purpose: "NOTES", label: "notesPlain"},
      {id: "username", type: "STRING", label: "ユーザ名"},
      {id: "credential", type: "CONCEALED", label: "認証情報", value: .},
      {id: "type", type: "MENU", label: "種類"},
      {id: "filename", type: "STRING", label: "ファイル名"},
      {id: "validFrom", type: "DATE", label: "有効開始年"},
      {id: "expires", type: "DATE", label: "有効期限"},
      {id: "hostname", type: "STRING", label: "ホスト名", value: $host}
    ]
  }'
}

items=(
  'OpenCode Go API Key=opencode-api-key=opencode.ai'
  'TinyFish API Key=tinyfish-api-key=agent.tinyfish.ai'
)
case "$host" in
  orange)
    items+=(
      'Discord Webhook Credential=discord-webhook=discord.com'
      'Penpot Secret Key=penpot-secret-key=orange.tail1e65cd.ts.net'
    )
    ;;
  citrus)
    items+=('Browser Control MCP Secret Key=browser-control-mcp-secret=localhost')
    ;;
  *)
    echo "Unknown host: $host" >&2
    exit 1
    ;;
esac

unset OP_CONNECT_HOST OP_CONNECT_TOKEN OP_SERVICE_ACCOUNT_TOKEN
sudo -v

trap 'op signout >/dev/null 2>&1 || true' EXIT

legacy_value() {
  local file="$legacy_dir/$1"
  if sudo test -s "$file"; then
    sudo cat "$file" | sed 's/^PENPOT_SECRET_KEY=//'
  fi
}

accounts=$(op account list --format json 2>/dev/null || true)
if jq -e 'length > 0' <<<"${accounts:-[]}" >/dev/null; then
  session=$(op signin)
else
  session=$(op account add --signin)
fi
eval "$session"
unset session

vaults=$(op vault list --format json)
if ! jq -e --arg name "$vault" 'any(.[]; .name == $name)' <<<"$vaults" >/dev/null; then
  op vault create "$vault" >/dev/null
  echo "Created vault: $vault"
fi

titles=$(op item list --vault "$vault" --format json)
for entry in "${items[@]}"; do
  IFS='=' read -r title legacy_name api_host <<<"$entry"
  value=$(legacy_value "$legacy_name")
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
  printf '%s' "$value" | item_json "$title" "$api_host" | op item create --vault "$vault" - >/dev/null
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

sudo install -d -m 0751 -o root -g root "$secrets_dir"
op read "op://$vault/TinyFish API Key/credential" |
  sudo install -m 0400 -o "$(id -un)" -g root /dev/stdin "$secrets_dir/tinyfishApiKey"
echo "Ready: $host can read every item it needs"
