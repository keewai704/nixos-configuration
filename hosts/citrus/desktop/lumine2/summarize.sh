out=/mnt/data/lumine2/client/summaries.md
log=$(mktemp --suffix=.txt)
trap 'rm -f "$log"' EXIT
journalctl --user -u lumine2-client --since "-${1:-30min}" -o short-iso --no-pager \
    | grep -oE '^[0-9T:+-]+|Thought: .+, Action:' | paste -d' ' - - \
    | grep 'Thought: [^,]' | sed -E 's/, Action:$//' >"$log" || true
if [[ ! -s "$log" ]]; then
    printf '\n## %s\n\n（この間の思考ログはありません。停止中の可能性があります）\n' "$(date '+%F %R')" >>"$out"
    exit 0
fi
summary=$(pi -p --no-session --no-tools --model opencode-go/deepseek-v4.1-flash:max \
    "@$log" "これはPCゲーム（現在はドラゴンクエストモンスターズ4）を自律プレイしているAIエージェント Lumine 2 の思考ログ（英語、時刻つき）です。この期間に何をしたかを日本語で簡潔にまとめてください。モンスターのスカウト・配合、スキルやレベルの変化、セーブ、買い物を優先して書き、詰まった・失敗した点や同じ行動の繰り返しがあれば挙げ、最後に一行で大目標（シーメーダに水の極意MAX+性格たかびしゃ、イエティに氷結の極意MAX+性格れいせい）への進み具合を書いてください。見出しは付けず箇条書きで。")
printf '\n## %s\n\n%s\n' "$(date '+%F %R')" "$summary" >>"$out"
notify-send -a "Lumine 2" -- "プレイのまとめ" "$(head -c 400 <<<"$summary")" || true
