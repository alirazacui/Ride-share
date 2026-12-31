#!/usr/bin/env bash
# Adds test rides to the current database. Asks from when until when, and how many.
#   scripts/add_rides.sh            add rides (use it as often as you like)
#   scripts/add_rides.sh --clear    remove all test people and their rides
cd "$(dirname "$0")/.." || exit 1
exec venv/bin/python manage.py add_test_rides "$@"
