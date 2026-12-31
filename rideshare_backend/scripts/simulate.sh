#!/usr/bin/env bash
# 100,000 made-up people in a database of their own (rideshare_simulation), then
# "Rides for you" is trained and tested on them. Your real data is not touched and no
# email is sent.  Usage: scripts/simulate.sh [number of people]
set -euo pipefail
cd "$(dirname "$0")/.."
export DB_NAME=rideshare_simulation REDIS_URL= EMAIL_HOST_USER= EMAIL_HOST_PASSWORD= \
       EMAIL_BACKEND=django.core.mail.backends.dummy.EmailBackend
dropdb --if-exists "$DB_NAME"
createdb "$DB_NAME"
venv/bin/python manage.py migrate -v 0
venv/bin/python manage.py simulate_city --users "${1:-100000}"
venv/bin/python manage.py train_recommender --data real --choices 6000 --workers 4
venv/bin/python manage.py recommender_speed
