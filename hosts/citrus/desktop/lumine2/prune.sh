home=${LUMINE2_HOME:-$HOME/.local/share/lumine2}
logs=$home/client/execution_data
retain=${LUMINE2_LOG_RETENTION_MINUTES:-1440}

[[ -d $logs ]] || exit 0

find "$logs" -maxdepth 1 -type f -name '*.jsonl' -mmin "+$retain" -print -delete
