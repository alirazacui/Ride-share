# Ride Share — Final Year Project

Route-matched ride sharing for Pakistan: passengers book seats on drivers'
daily routes and share the petrol cost.

| Folder | What |
|---|---|
| `rideshare_backend/` | Django + Django REST Framework API, admin panel (`/panel/`) |
| `rideshare_frontend/` | Flutter app (Android, iOS, web) |

How the chatbot works and how it was trained: [`rideshare_backend/assistant/README.md`](rideshare_backend/assistant/README.md)

---

## Run it on a new computer

### 1. Get the code
```bash
git clone https://github.com/alirazacui/Ride-share.git
cd Ride-share
```

### 2. Backend (Python 3.12+)

**Windows (PowerShell):**
```powershell
cd rideshare_backend
py -m venv venv
venv\Scripts\Activate.ps1           # if blocked, run once: Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
pip install -r requirements.txt
copy .env.example .env
python manage.py migrate
python manage.py createsuperuser
python manage.py seed_demo_rides
python manage.py runserver 0.0.0.0:8000
```
(In Command Prompt use `venv\Scripts\activate.bat`. When it works the prompt starts with `(venv)`.)

**Linux / macOS:**
```bash
cd rideshare_backend
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
python manage.py migrate            # creates a fresh, empty database
python manage.py createsuperuser    # your admin login
python manage.py seed_demo_rides    # optional: demo drivers + upcoming rides
python manage.py runserver 0.0.0.0:8000
```
- Admin panel: http://127.0.0.1:8000/panel/
- API docs: http://127.0.0.1:8000/api/docs/
- Email OTP codes are printed in this terminal while testing.
- Demo driver logins: `hamza@demo.rideshare.local` / `Demo#Pass1` (also ayesha, bilal, usman, mahnoor, saad).

### 3. App (Flutter stable)
In a second terminal:
```bash
cd rideshare_frontend
flutter pub get
flutter run -d chrome                       # in the browser
flutter run                                 # Android emulator (talks to 10.0.2.2:8000)
flutter run --dart-define=API_BASE_URL=http://<PC-IP>:8000   # real phone on the same Wi-Fi
```

### 4. Tests
```bash
cd rideshare_backend && python manage.py test
cd rideshare_frontend && flutter test
```

---

## PostgreSQL (Linux)
```bash
sudo -u postgres createuser --createdb "$USER"   # once
createdb rideshare
```
Set `DB_NAME=rideshare` in `rideshare_backend/.env`, then run `python manage.py migrate`
(empty database) or `scripts/move_to_postgres.sh` (copies your `db.sqlite3`).

## Redis and Celery (Linux, optional)
With Redis, emails are sent by a background worker, so nobody waits for the mail
server. Without it everything works too, emails are just sent directly.
```bash
sudo apt install redis-server                    # once
echo "REDIS_URL=redis://127.0.0.1:6379" >> rideshare_backend/.env   # once
rideshare_backend/scripts/start.sh               # server and worker together
```

## Urdu

People choose English or اردو on the login page or under Profile, Account. The Urdu texts are in
`rideshare_frontend/assets/i18n/ur.json` as `"English text": "Urdu text"`, where `{0}` stands for a
name or a number. Correct a sentence there and build the app again. Run the app with
`--dart-define=LOG_MISSING_TEXTS=true` to print every text that has no Urdu yet.

## "Rides for you" on simulated people

`rideshare_backend/scripts/simulate.sh` makes 100,000 made-up people with rides, bookings and
ratings, then trains and tests the ride recommendations on them (PostgreSQL, allow about an hour;
`scripts/simulate.sh 5000` is a quick try). It works in its own database, `rideshare_simulation`,
sends no email and never touches your real data. The results are results on *simulated* people.
Remove it again with `dropdb rideshare_simulation`.

## Test APK
Every push builds an APK on GitHub. Download it on the phone from
**Releases → Test APK**. The phone must be on the same Wi-Fi as the computer that runs
the server. If the computer's address changed, tap **Server** on the login page.

---

## About the database
The database file (`db.sqlite3`) and uploaded pictures (`media/`) are **not** in
this repository — they contain users' personal data (CNICs, phone numbers).
Every computer starts with its own empty database (step 2). To share one set of
data between computers, run the backend on one machine and point the other
app at it with `API_BASE_URL`, or use the online server.
