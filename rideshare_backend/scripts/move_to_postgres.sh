#!/usr/bin/env bash
# Copies everything from db.sqlite3 into the PostgreSQL database named in .env.
# db.sqlite3 itself is only read, so it stays as a backup.
set -euo pipefail
cd "$(dirname "$0")/.."
python=venv/bin/python
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT   # the copy holds personal data

$python manage.py shell -v 0 -c "
from django.db import connection
assert connection.vendor == 'postgresql', 'Set DB_NAME in .env first.'"
$python manage.py migrate -v 0
$python manage.py shell -v 0 -c "
from accounts.models import User
assert not User.objects.exists(), 'PostgreSQL already has users: nothing was copied.'"

sqlite() { DB_NAME= SQLITE_PATH="$work/copy.sqlite3" $python manage.py "$@"; }
count='
from django.apps import apps
skip = ("contenttypes", "sessions", "auth")
for m in sorted(apps.get_models(), key=lambda m: m._meta.label):
    if m._meta.app_label not in skip: print(m._meta.label, m._base_manager.count())'

cp "${SQLITE_FILE:-db.sqlite3}" "$work/copy.sqlite3"
sqlite migrate -v 0
sqlite dumpdata --natural-foreign -e contenttypes -e auth.permission -e sessions \
    -o "$work/data.json" -v 0
# Default settings that the migrations created are replaced by yours.
$python manage.py shell -v 0 -c "
from rides.models import FareSettings
FareSettings.objects.all().delete()"
$python manage.py loaddata "$work/data.json"

sqlite shell -v 0 -c "$count" > "$work/before"
$python manage.py shell -v 0 -c "$count" > "$work/after"
diff "$work/before" "$work/after" && echo "Everything was copied: $(awk '{n+=$2} END {print n}' "$work/after") records."
