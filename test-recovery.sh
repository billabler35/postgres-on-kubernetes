#!/usr/bin/env bash
# Deletes the PostgreSQL pod, times the recovery, checks the data,
# and writes the results into README.md.
set -euo pipefail
K="sudo k3s kubectl"
sql() { $K exec postgres-0 -- psql -U postgres -tAqc "$1"; }

[ -f README.md ] || { echo "Run this in the folder that holds README.md"; exit 1; }
$K wait --for=condition=Ready pod/postgres-0 --timeout=120s

echo "Adding test data..."
stamp="still here $(date +%s)"
sql "CREATE TABLE IF NOT EXISTS recovery_test (note text)"
sql "INSERT INTO recovery_test VALUES ('$stamp')"
ip_before=$($K get pod postgres-0 -o jsonpath='{.status.podIP}')

echo "Deleting the pod and timing the recovery..."
start=$(date +%s.%N)
$K delete pod postgres-0
until sql "SELECT 1" >/dev/null 2>&1; do
  if [ $(( $(date +%s) - ${start%.*} )) -gt 300 ]; then
    echo "Not back after 5 minutes. Run: $K describe pod postgres-0"; exit 1
  fi
  sleep 0.5
done
secs=$(awk -v a="$start" -v b="$(date +%s.%N)" 'BEGIN{printf "%.1f", b-a}')

if [ "$(sql "SELECT count(*) FROM recovery_test WHERE note='$stamp'")" = "1" ]; then ok=yes; else ok=NO; fi
ip_after=$($K get pod postgres-0 -o jsonpath='{.status.podIP}')
model=$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo "unknown model")
cpu=$(lscpu | awk -F: '/^Model name/{sub(/^ +/,"",$2); print $2; exit}')
mem=$(free -h | awk '/^Mem/{print $2}')
os=$(. /etc/os-release; echo "$PRETTY_NAME")

{
  echo "## My results"
  echo
  echo "- Machine: $model, $cpu, $mem memory, $os"
  echo "- Versions: $(sudo k3s --version | awk 'NR==1{print $1, $3}'), PostgreSQL $(sql 'SHOW server_version')"
  echo "- Recovery time: $secs seconds from deleting the pod to the database answering a query"
  echo "- Data survived: $ok"
  if [ "$ip_before" = "$ip_after" ]; then
    echo "- Pod IP address: $ip_after, the same before and after"
  else
    echo "- Pod IP address: changed from $ip_before to $ip_after, so apps should connect to the Service name, not an IP address"
  fi
  echo "- Tested on: $(date +%F)"
  echo
} > results.md

cp README.md README.md.bak
awk '/^## My results/{while((getline l < "results.md")>0) print l; skip=1; next} /^## /{skip=0} !skip' README.md.bak > README.md
echo; cat results.md; echo "README.md is updated."
