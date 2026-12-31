#!/bin/bash
# Starts the server and the background worker (emails, timed jobs) together.
# Ctrl + C stops both.
cd "$(dirname "$0")/.." || exit 1
venv/bin/celery -A rideshare worker -B --loglevel=INFO --concurrency=2 &
worker=$!
trap 'kill $worker 2>/dev/null; wait $worker' EXIT
venv/bin/python manage.py runserver "${1:-0.0.0.0:8000}"
