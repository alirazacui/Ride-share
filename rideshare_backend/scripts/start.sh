#!/bin/bash
# Starts the server and the background worker (emails, timed jobs) together.
# Ctrl + C stops both.
cd "$(dirname "$0")/.." || exit 1
# Links in emails need the address the Wi-Fi gave this computer today. An online
# address in .env (https) stays as it is.
ip=$(ip route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
if [ -n "$ip" ] && ! grep -q '^SITE_URL=https' .env; then
  export SITE_URL="http://$ip:8000"
  echo "Phones on the same Wi-Fi use this server address: $ip"
fi
venv/bin/celery -A rideshare worker -B --loglevel=INFO --concurrency=2 &
worker=$!
trap 'kill $worker 2>/dev/null; wait $worker' EXIT
venv/bin/python manage.py runserver "${1:-0.0.0.0:8000}"
