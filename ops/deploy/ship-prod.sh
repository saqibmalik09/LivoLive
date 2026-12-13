#!/usr/bin/env bash
# One command for the live Hostinger box: pull, apply new SQL, deploy services
# whose files changed. Secrets in each /opt/sklive-*/.env are never overwritten.
#
#   sudo bash /opt/livolive/ops/deploy/ship-prod.sh
#   sudo bash /opt/livolive/ops/deploy/ship-prod.sh -y
#   sudo BRANCH=perf/live-room-latency bash /opt/livolive/ops/deploy/ship-prod.sh -y
#
# First run records every migration file already in the clone as applied (this
# database was copied from the previous host). After that, only files git adds
# that are not in public.sklive_schema_migrations are applied.
set -euo pipefail

CLONE="${CLONE:-/opt/livolive}"
DB_CONTAINER="${DB_CONTAINER:-supabase-db-mnq3vesx0syflb0m0bot3oa2}"
MIGRATIONS="$CLONE/apps/mobile/supabase/migrations"
SERVICES=(gateway admin super-admin master-panel merchant-panel events landing)
YES=0
BRANCH="${BRANCH:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -y|--yes) YES=1 ;;
    -h|--help)
      sed -n '2,12p' "$0"
      exit 0
      ;;
    *)
      echo "unknown argument: $1 (use -y for non-interactive)" >&2
      exit 2
      ;;
  esac
  shift
done

HERE="$(cd "$(dirname "$0")" && pwd)"

[[ -d "$CLONE/.git" ]] || { echo "missing git clone at $CLONE" >&2; exit 1; }

if ! git -C "$CLONE" diff --quiet || ! git -C "$CLONE" diff --cached --quiet; then
  echo "!! $CLONE has local modifications. Nothing deployed." >&2
  git -C "$CLONE" status --short >&2
  echo "   git -C $CLONE checkout -- ." >&2
  exit 1
fi

if [[ -z "$BRANCH" ]]; then
  BRANCH="$(git -C "$CLONE" branch --show-current)"
fi
[[ -n "$BRANCH" ]] || { echo "could not detect branch; set BRANCH=" >&2; exit 1; }

echo "==> pull $BRANCH into $CLONE"
git -C "$CLONE" fetch --prune origin
git -C "$CLONE" checkout "$BRANCH"
git -C "$CLONE" pull --ff-only origin "$BRANCH"
HEAD_SHA="$(git -C "$CLONE" rev-parse --short HEAD)"
echo "==> clone at $HEAD_SHA on $BRANCH"

psql_db() {
  docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 "$@"
}

apply_pending_sql() {
  if ! docker ps --format '{{.Names}}' | grep -qx "$DB_CONTAINER"; then
    echo "!! database container $DB_CONTAINER is not running; skipping SQL" >&2
    return 0
  fi
  [[ -d "$MIGRATIONS" ]] || { echo "missing $MIGRATIONS" >&2; exit 1; }

  psql_db <<'SQL'
CREATE TABLE IF NOT EXISTS public.sklive_schema_migrations (
  filename text PRIMARY KEY,
  applied_at timestamptz NOT NULL DEFAULT now()
);
SQL

  local count
  count="$(docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -tAc \
    'SELECT count(*) FROM public.sklive_schema_migrations')"
  count="${count//[[:space:]]/}"

  if [[ "$count" == "0" ]]; then
    echo "==> first run: recording existing SQL files as already applied"
    local f base
    for f in "$MIGRATIONS"/*.sql; do
      base="$(basename "$f")"
      docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 \
        -c "INSERT INTO public.sklive_schema_migrations (filename) VALUES ('${base//\'/\'\'}') ON CONFLICT DO NOTHING;" >/dev/null
    done
    echo "==> baselined $(ls -1 "$MIGRATIONS"/*.sql | wc -l) files"
    echo "    future new .sql files will be applied automatically"
    # Files that landed in git after the DB copy can be recorded above but
    # still missing as tables. Create them now if Postgres does not have them.
    local t have_t
    t="lucky_gift_count_svgas"
    have_t="$(docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -tAc \
      "SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='$t'")"
    have_t="${have_t//[[:space:]]/}"
    if [[ "$have_t" != "1" ]]; then
      echo "==> $t is missing; applying 20261213180000_lucky_gift_count_svgas.sql"
      docker exec -i "$DB_CONTAINER" \
        psql -U postgres -d postgres -v ON_ERROR_STOP=1 \
        < "$MIGRATIONS/20261213180000_lucky_gift_count_svgas.sql"
      docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres \
        -c "NOTIFY pgrst, 'reload schema';" >/dev/null
    fi
    return 0
  fi

  local applied=0
  local f base
  for f in "$MIGRATIONS"/*.sql; do
    base="$(basename "$f")"
    local have
    have="$(docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -tAc \
      "SELECT 1 FROM public.sklive_schema_migrations WHERE filename = '${base//\'/\'\'}'")"
    have="${have//[[:space:]]/}"
    [[ "$have" == "1" ]] && continue
    echo "==> applying $base"
    docker exec -i "$DB_CONTAINER" \
      psql -U postgres -d postgres -v ON_ERROR_STOP=1 < "$f"
    docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 \
      -c "INSERT INTO public.sklive_schema_migrations (filename) VALUES ('${base//\'/\'\'}') ON CONFLICT DO NOTHING;" >/dev/null
    applied=$((applied + 1))
  done

  if [[ "$applied" -gt 0 ]]; then
    echo "==> applied $applied migration(s); reloading PostgREST schema cache"
    docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -c "NOTIFY pgrst, 'reload schema';" >/dev/null
  else
    echo "==> no pending SQL"
  fi
}

echo
echo "==> SQL"
apply_pending_sql

echo
echo "==> services"
export SKIP_PULL=1
if [[ "$YES" == "1" ]]; then
  export SKLIVE_DEPLOY_YES=1
fi

deployed=()
skipped=()
for SERVICE in "${SERVICES[@]}"; do
  DEST="/opt/sklive-${SERVICE}"
  case "$SERVICE" in
    gateway)        SRC="apps/gateway" ;;
    admin)          SRC="apps/admin-panel" ;;
    super-admin)    SRC="apps/super-admin" ;;
    master-panel)   SRC="apps/master-panel" ;;
    merchant-panel) SRC="apps/merchant-panel" ;;
    events)         SRC="apps/events" ;;
    landing)        SRC="apps/landing" ;;
  esac
  if [[ ! -d "$DEST" ]]; then
    echo "==> skip $SERVICE (no $DEST)"
    skipped+=("$SERVICE")
    continue
  fi
  if diff -rq \
    --exclude='.env' --exclude='.env.coolify' --exclude='node_modules' \
    --exclude='.next' --exclude='next-env.d.ts' --exclude='tsconfig.tsbuildinfo' \
    --exclude='._*' \
    "$CLONE/$SRC" "$DEST" >/dev/null 2>&1; then
    echo "==> skip $SERVICE (unchanged)"
    skipped+=("$SERVICE")
    continue
  fi
  echo "==> deploy $SERVICE"
  "$HERE/update-from-git.sh" "$SERVICE" "$BRANCH"
  deployed+=("$SERVICE")
done

echo
echo "==> done $HEAD_SHA on $BRANCH"
echo "    deployed: ${deployed[*]:-(none)}"
echo "    skipped:  ${skipped[*]:-(none)}"
echo "    next time: sudo bash $CLONE/ops/deploy/ship-prod.sh -y"
