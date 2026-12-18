#!/usr/bin/env bash
# 功能：掃描單一 Redis Standalone 上符合輸入 Key 或 pattern 的 Keys，並以 UNLINK 刪除（不支援時改用 DEL）。
# 用途：清理指定 Redis Keys；刪除前會列出匹配結果並要求輸入 YES 確認。

set -euo pipefail

read -rp "Redis IP [127.0.0.1]: " HOST
HOST="${HOST:-127.0.0.1}"

read -rp "Redis Port [6379]: " PORT
PORT="${PORT:-6379}"

read -rs -p "Redis Password (留空表示免密碼): " PASS
echo ""
if [ -n "$PASS" ]; then
  export REDISCLI_AUTH="$PASS"
  unset PASS
fi

echo "請輸入要刪除的 Key 或 pattern（一行一個，輸入完按空白行結束）："
PATTERNS=()
while IFS= read -r line; do
  [ -z "$line" ] && break
  PATTERNS+=("$line")
done

if [ "${#PATTERNS[@]}" -eq 0 ]; then
  echo "未輸入任何 Key 或 pattern，已取消。"
  unset REDISCLI_AUTH || true
  exit 0
fi

KEYS=()
for pattern in "${PATTERNS[@]}"; do
  cursor="0"
  while :; do
    if ! out=$(redis-cli --raw -h "$HOST" -p "$PORT" SCAN "$cursor" MATCH "$pattern" COUNT 500); then
      echo "SCAN 查詢失敗，pattern: $pattern" >&2
      unset REDISCLI_AUTH || true
      exit 1
    fi

    cursor=$(printf '%s\n' "$out" | sed -n '1p')
    if [[ ! "$cursor" =~ ^[0-9]+$ ]]; then
      echo "SCAN 回傳無效結果，pattern: $pattern" >&2
      unset REDISCLI_AUTH || true
      exit 1
    fi

    while IFS= read -r key; do
      [ -z "$key" ] && continue
      duplicate=false
      for existing in "${KEYS[@]}"; do
        if [[ "$existing" == "$key" ]]; then
          duplicate=true
          break
        fi
      done
      if [[ "$duplicate" == false ]]; then
        KEYS+=("$key")
      fi
    done < <(printf '%s\n' "$out" | sed '1d')

    [ "$cursor" = "0" ] && break
  done
done

if [ "${#KEYS[@]}" -eq 0 ]; then
  echo "沒有找到符合的 Key，已取消。"
  unset REDISCLI_AUTH || true
  exit 0
fi

echo ""
echo "=== 目標資訊: ${HOST}:${PORT} (Standalone) ==="
for k in "${KEYS[@]}"; do
  ktype=$(redis-cli -h "$HOST" -p "$PORT" TYPE "$k" 2>/dev/null || echo "ERR")
  ttl=$(redis-cli -h "$HOST" -p "$PORT" TTL "$k" 2>/dev/null || echo "ERR")
  echo "  - $k | type: $ktype | ttl: ${ttl}s"
done

echo ""
read -rp "確定要刪除以上 ${#KEYS[@]} 個 Key 嗎？輸入 YES 確認: " CONFIRM
if [ "$CONFIRM" != "YES" ]; then
  echo "已取消刪除。"
  unset REDISCLI_AUTH || true
  exit 0
fi

for k in "${KEYS[@]}"; do
  if out=$(redis-cli -h "$HOST" -p "$PORT" UNLINK "$k" 2>&1); then
    echo "UNLINK $k -> $out"
  elif [[ "$out" == *"unknown command"* ]]; then
    out=$(redis-cli -h "$HOST" -p "$PORT" DEL "$k" 2>&1)
    echo "DEL $k -> $out"
  else
    echo "ERR $k -> $out"
  fi
done

unset REDISCLI_AUTH || true