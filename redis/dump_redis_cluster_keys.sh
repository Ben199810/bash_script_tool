# 功能：掃描 Redis Cluster 的所有 Master，輸出符合 PATTERNS 的 Key、類型、TTL 與資料內容。
# 用途：檢視或除錯 Cluster 中指定 Key 的資料；執行前請先設定要查詢的 PATTERNS。

read -r -s -p "Redis password: " REDISCLI_AUTH
printf '\n'
if [ -z "$REDISCLI_AUTH" ]; then
  echo "Redis password cannot be empty." >&2
  exit 1
fi
export REDISCLI_AUTH

read -r -p "Redis seed host [127.0.0.1]: " SEED_HOST
SEED_HOST="${SEED_HOST:-127.0.0.1}"
read -r -p "Redis seed port [6379]: " SEED_PORT
SEED_PORT="${SEED_PORT:-6379}"
MAX_ITEMS="${MAX_ITEMS:-50}"
PATTERNS=()

dump_key() {
  local host="$1" port="$2" key="$3"
  local ktype ttl

  ktype=$(redis-cli --raw -h "$host" -p "$port" TYPE "$key")
  ttl=$(redis-cli --raw -h "$host" -p "$port" TTL "$key")

  echo "  - Key: $key (type: $ktype, ttl: ${ttl}s)"
  case "$ktype" in
    string)
      redis-cli --raw -h "$host" -p "$port" GET "$key" | sed 's/^/      /'
      ;;
    hash)
      redis-cli --raw -h "$host" -p "$port" HSCAN "$key" 0 COUNT "$MAX_ITEMS" | sed 's/^/      /'
      ;;
    zset)
      redis-cli --raw -h "$host" -p "$port" ZREVRANGE "$key" 0 "$((MAX_ITEMS - 1))" WITHSCORES | sed 's/^/      /'
      ;;
    list)
      redis-cli --raw -h "$host" -p "$port" LRANGE "$key" 0 "$((MAX_ITEMS - 1))" | sed 's/^/      /'
      ;;
    set)
      redis-cli --raw -h "$host" -p "$port" SSCAN "$key" 0 COUNT "$MAX_ITEMS" | sed 's/^/      /'
      ;;
    *)
      echo "      (unsupported type: $ktype)"
      ;;
  esac
}

# 取出所有 master 的 ip:port（若內網與公告 IP 不同，視環境替換欄位）
MASTERS=$(redis-cli -h "$SEED_HOST" -p "$SEED_PORT" CLUSTER NODES \
  | awk '$3 ~ /master/ {split($2, a, "@"); print a[1]}')

for addr in $MASTERS; do
  host="${addr%:*}"
  port="${addr##*:}"
  echo "=== Master: $host:$port ==="
  for pat in "${PATTERNS[@]}"; do
    cursor="0"
    while :; do
      out=$(redis-cli --raw -h "$host" -p "$port" SCAN "$cursor" MATCH "$pat" COUNT 500)
      cursor=$(echo "$out" | head -n1)
      keys=$(echo "$out" | tail -n +2 | sed '/^$/d')
      if [ -n "$keys" ]; then
        while IFS= read -r key; do
          dump_key "$host" "$port" "$key"
        done <<< "$keys"
      fi
      [ "$cursor" = "0" ] && break
    done
  done
done
