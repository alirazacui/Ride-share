# RideShare Backend (Django + DRF)

## Run
```bash
source venv/bin/activate
pip install -r requirements.txt
python manage.py migrate
python manage.py createsuperuser      # admin panel login
python manage.py runserver 0.0.0.0:8000
```
- API docs (try every endpoint): http://127.0.0.1:8000/api/docs/
- Admin panel (verify users/drivers/vehicles): http://127.0.0.1:8000/admin/
- Email OTPs are printed in the runserver terminal.
- Tests: `python manage.py test`
- Expire unanswered booking requests (cron): `python manage.py expire_bookings`

All endpoints are under `/api/v1/` and use `Authorization: Bearer <access>`.
Errors from business rules look like `{"detail": "...", "code": "..."}`.

## User journey
| Step | Endpoint | Who |
|---|---|---|
| Sign up (first_name, email, password, cnic) | `POST auth/register/` | anyone |
| Verify email OTP → returns tokens | `POST auth/verify-email/` (`auth/resend-otp/`) | anyone |
| Log in (email, password) | `POST auth/login/` → `auth/token/refresh/`, `auth/logout/` | anyone |
| Forgot password | `POST auth/forgot-password/` → `auth/reset-password/` | anyone |
| Browse / search rides | `GET rides/browse/`, `GET rides/browse/{id}/` | any logged-in user |
| Complete profile (phone, gender, address, photos, CNIC images) | `PATCH profile/` (multipart) → `POST profile/submit/` | user |
| **Admin verifies profile** → `can_book = true` | Django admin → Users → action | admin |
| Book a ride | `POST bookings/`, `GET bookings/`, `POST bookings/{id}/cancel/` | verified user |
| Driver details (license no + images) | `PATCH profile/` → `POST profile/submit-driver/` | user |
| Add vehicle | `POST vehicles/` (multipart) | user with driver details |
| **Admin verifies driver + vehicle** → `can_offer_rides = true` | Django admin | admin |
| Fare estimate / post ride | `POST rides/mine/fare-estimate/`, `POST rides/mine/` | verified driver |
| Manage booking requests | `GET bookings/requests/`, `POST .../{id}/accept/`, `.../{id}/reject/` | driver |
| Cancel / start / complete ride | `POST rides/mine/{id}/cancel/`, `start/`, `complete/` | driver |
| Notifications | `GET notifications/`, `unread-count/`, `{id}/read/`, `read-all/` | user |

`GET profile/` returns `can_book`, `can_offer_rides`, `missing_profile_fields` and
`missing_driver_fields` so the app knows what to ask the user for.

## Apps
- `accounts` — user, email OTP, profile & driver verification, CNIC blacklist, audit log
- `vehicles` — driver vehicles (admin-verified)
- `rides` — route, stops, trip, fare calculation, search/matching
- `bookings` — seat booking with locking, accept/reject/cancel/expire
- `notifications` — in-app notifications
- `common` — shared validators, pagination, geo helpers

Business rules (fare rates, OTP expiry, search radius, booking timeout…) are in
`RIDESHARE` in `rideshare/settings.py`.

## Test rides (speed test)

`scripts/add_rides.sh` asks for a start, an end and the number of rides, and adds them to the
current database, driven and booked by verified test people (`person1@test.rideshare.invalid` …).
It also asks for the kind (inside cities, from city to city with stops on the way, or both) and
the cities. More cities, places and roads: `CITIES`, `TOWNS` and `ROADS` in `add_test_rides.py`.
The lines follow real roads (OSRM, © OpenStreetMap contributors), saved in `rides/test_roads.json.gz`;
a new pair of places is looked up once and needs internet.
Run it as often as you like; the same people are used again. `scripts/add_rides.sh --clear`
removes all test people and their rides. Remove them before the server goes online: they all
share the demo password.

Measured on the laptop on 31 Dec 2026 with 1,011 people and 10,014 rides, inside the server
(without Wi-Fi), middle of 6 tries: ride list 109 ms, rides near Multan 147 ms, search by place
name 147 ms (about 4,000 ms before the search moved into the database), "Rides for you" 443 ms,
admin panel pages 28 to 303 ms.
