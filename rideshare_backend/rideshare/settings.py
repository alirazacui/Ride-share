"""
Django settings for the RideShare backend.

Values that change per environment are read from a `.env` file
(see `.env.example`). Defaults are safe for local development.
"""

import os
import sys
from datetime import timedelta
from pathlib import Path

from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / '.env')


def env_bool(name, default=False):
    return os.getenv(name, str(default)).strip().lower() in ('1', 'true', 'yes', 'on')


def env_list(name, default=''):
    return [item.strip() for item in os.getenv(name, default).split(',') if item.strip()]


# ---------------------------------------------------------------------------
# Core
# ---------------------------------------------------------------------------
SECRET_KEY = os.getenv(
    'SECRET_KEY',
    'django-insecure-dev-only-change-me-z%n_7k#^fw!kzh6*%*kto6#t)a+=(q$j$3z',
)
DEBUG = env_bool('DEBUG', True)
# '*' in debug so the Flutter emulator/phone (10.0.2.2, LAN IP) can reach the server.
ALLOWED_HOSTS = env_list('ALLOWED_HOSTS', '*' if DEBUG else 'localhost,127.0.0.1')

INSTALLED_APPS = [
    'django.contrib.admin',
    'django.contrib.auth',
    'django.contrib.contenttypes',
    'django.contrib.sessions',
    'django.contrib.messages',
    'django.contrib.staticfiles',

    # Third party
    'rest_framework',
    'rest_framework_simplejwt',
    'rest_framework_simplejwt.token_blacklist',
    'corsheaders',
    'django_filters',
    'drf_spectacular',

    # Local apps
    'accounts',
    'vehicles',
    'rides',
    'bookings',
    'notifications',
    'safety',
    'assistant',
    'dashboard',
]

MIDDLEWARE = [
    'django.middleware.security.SecurityMiddleware',
    'corsheaders.middleware.CorsMiddleware',
    'django.contrib.sessions.middleware.SessionMiddleware',
    'django.middleware.common.CommonMiddleware',
    'django.middleware.csrf.CsrfViewMiddleware',
    'django.contrib.auth.middleware.AuthenticationMiddleware',
    'django.contrib.messages.middleware.MessageMiddleware',
    'django.middleware.clickjacking.XFrameOptionsMiddleware',
]

ROOT_URLCONF = 'rideshare.urls'

TEMPLATES = [
    {
        'BACKEND': 'django.template.backends.django.DjangoTemplates',
        'DIRS': [],
        'APP_DIRS': True,
        'OPTIONS': {
            'context_processors': [
                'django.template.context_processors.request',
                'django.contrib.auth.context_processors.auth',
                'django.contrib.messages.context_processors.messages',
                'dashboard.context_processors.panel',
            ],
        },
    },
]

WSGI_APPLICATION = 'rideshare.wsgi.application'

# ---------------------------------------------------------------------------
# Database (SQLite for now; switch to PostgreSQL/Supabase later)
# ---------------------------------------------------------------------------
# PostgreSQL when DB_NAME is set in .env, otherwise a SQLite file (nothing to install).
if os.getenv('DB_NAME'):
    DATABASES = {
        'default': {
            'ENGINE': 'django.db.backends.postgresql',
            'NAME': os.environ['DB_NAME'],
            # Empty user, password and host: sign in as the computer's own user.
            'USER': os.getenv('DB_USER', ''),
            'PASSWORD': os.getenv('DB_PASSWORD', ''),
            'HOST': os.getenv('DB_HOST', ''),
            'PORT': os.getenv('DB_PORT', ''),
            'CONN_MAX_AGE': 60,
            'CONN_HEALTH_CHECKS': True,
        }
    }
else:
    DATABASES = {
        'default': {
            'ENGINE': 'django.db.backends.sqlite3',
            'NAME': os.getenv('SQLITE_PATH') or BASE_DIR / 'db.sqlite3',
            # Take the write lock when a transaction starts and wait for it, so two
            # people booking at the same moment queue up instead of getting
            # "database is locked".
            'OPTIONS': {'transaction_mode': 'IMMEDIATE', 'timeout': 20},
        }
    }

DEFAULT_AUTO_FIELD = 'django.db.models.BigAutoField'
AUTH_USER_MODEL = 'accounts.User'

AUTH_PASSWORD_VALIDATORS = [
    {'NAME': 'django.contrib.auth.password_validation.MinimumLengthValidator',
     'OPTIONS': {'min_length': 8}},
    {'NAME': 'django.contrib.auth.password_validation.CommonPasswordValidator'},
    {'NAME': 'common.validators.StrongPasswordValidator'},
]

# scrypt is as strong as Django's default here but several times faster to check,
# so logging in does not take seconds. Old passwords still work and are upgraded.
PASSWORD_HASHERS = [
    'django.contrib.auth.hashers.ScryptPasswordHasher',
    'django.contrib.auth.hashers.PBKDF2PasswordHasher',
]

if 'test' in sys.argv:
    # Fast hashing keeps the test suite quick. Never used outside tests.
    PASSWORD_HASHERS = ['django.contrib.auth.hashers.MD5PasswordHasher']

# ---------------------------------------------------------------------------
# I18N / time
# ---------------------------------------------------------------------------
LANGUAGE_CODE = 'en-us'
TIME_ZONE = 'Asia/Karachi'
USE_I18N = True
USE_TZ = True

# ---------------------------------------------------------------------------
# Static & media
# ---------------------------------------------------------------------------
STATIC_URL = 'static/'
STATIC_ROOT = BASE_DIR / 'staticfiles'
MEDIA_URL = '/media/'
MEDIA_ROOT = BASE_DIR / 'media'

# ---------------------------------------------------------------------------
# Email — console backend prints the OTP email in the runserver terminal.
# ---------------------------------------------------------------------------
MAILERS = {
    'default': {
        'BACKEND': os.getenv('EMAIL_BACKEND', 'django.core.mail.backends.console.EmailBackend'),
    },
}
# Real emails (OTP, SOS): set EMAIL_HOST and the values below in .env.
if os.getenv('EMAIL_HOST'):
    MAILERS['default'] = {
        'BACKEND': 'django.core.mail.backends.smtp.EmailBackend',
        'OPTIONS': {
            'host': os.getenv('EMAIL_HOST'),
            'port': int(os.getenv('EMAIL_PORT', 587)),
            'username': os.getenv('EMAIL_HOST_USER', ''),
            'password': os.getenv('EMAIL_HOST_PASSWORD', ''),
            'use_tls': env_bool('EMAIL_USE_TLS', True),
            'timeout': 6,  # an SOS sends two emails and the app waits for both
        },
    }
DEFAULT_FROM_EMAIL = os.getenv('DEFAULT_FROM_EMAIL', 'RideShare <no-reply@rideshare.local>')

# ---------------------------------------------------------------------------
# Redis: shared cache and the Celery queue. Leave REDIS_URL empty to run without.
# ---------------------------------------------------------------------------
REDIS_URL = '' if 'test' in sys.argv else os.getenv('REDIS_URL', '').rstrip('/')
if REDIS_URL:
    # Own database numbers, away from other projects on the same Redis.
    CACHES = {'default': {'BACKEND': 'common.cache.ForgivingRedisCache',
                          'LOCATION': f'{REDIS_URL}/9', 'KEY_PREFIX': 'rideshare'}}
    CELERY_BROKER_URL = f'{REDIS_URL}/8'
CELERY_BROKER_CONNECTION_RETRY_ON_STARTUP = True
CELERY_BROKER_TRANSPORT_OPTIONS = {'socket_connect_timeout': 2, 'max_retries': 1}
CELERY_TASK_DEFAULT_QUEUE = 'rideshare'
CELERY_TASK_IGNORE_RESULT = True
CELERY_TIMEZONE = TIME_ZONE
CELERY_BEAT_SCHEDULE_FILENAME = str(BASE_DIR / 'celerybeat-schedule')
CELERY_BEAT_SCHEDULE = {
    'due-jobs': {'task': 'notifications.tasks.due_jobs', 'schedule': 60},
}

# ---------------------------------------------------------------------------
# Django REST Framework
# ---------------------------------------------------------------------------
REST_FRAMEWORK = {
    'DEFAULT_AUTHENTICATION_CLASSES': (
        'rest_framework_simplejwt.authentication.JWTAuthentication',
    ),
    'DEFAULT_PERMISSION_CLASSES': (
        'rest_framework.permissions.IsAuthenticated',
    ),
    'DEFAULT_FILTER_BACKENDS': (
        'django_filters.rest_framework.DjangoFilterBackend',
        'rest_framework.filters.OrderingFilter',
    ),
    'DEFAULT_PAGINATION_CLASS': 'common.pagination.StandardPagination',
    'DEFAULT_SCHEMA_CLASS': 'drf_spectacular.openapi.AutoSchema',
}

SIMPLE_JWT = {
    'ACCESS_TOKEN_LIFETIME': timedelta(minutes=int(os.getenv('JWT_ACCESS_MINUTES', 60))),
    'REFRESH_TOKEN_LIFETIME': timedelta(days=int(os.getenv('JWT_REFRESH_DAYS', 30))),
    'ROTATE_REFRESH_TOKENS': True,
    'BLACKLIST_AFTER_ROTATION': True,
    'UPDATE_LAST_LOGIN': True,
    'AUTH_HEADER_TYPES': ('Bearer',),
}

SPECTACULAR_SETTINGS = {
    'TITLE': 'RideShare API',
    'DESCRIPTION': 'Backend APIs for the RideShare mobile app.',
    'VERSION': '1.0.0',
    'SERVE_INCLUDE_SCHEMA': False,
    'COMPONENT_SPLIT_REQUEST': True,
    'ENUM_NAME_OVERRIDES': {
        'UserStatusEnum': 'accounts.models.User.Status',
        'DriverStatusEnum': 'accounts.models.User.DriverStatus',
        'VehicleStatusEnum': 'vehicles.models.Vehicle.Status',
        'TripStatusEnum': 'rides.models.Trip.Status',
        'BookingStatusEnum': 'bookings.models.Booking.Status',
        'PaymentStatusEnum': 'bookings.models.Booking.PaymentStatus',
        'PartyEnum': 'bookings.models.Booking.Party',
    },
}

# ---------------------------------------------------------------------------
# CORS (Flutter web / debugging tools)
# ---------------------------------------------------------------------------
CORS_ALLOW_ALL_ORIGINS = DEBUG
CORS_ALLOWED_ORIGINS = env_list('CORS_ALLOWED_ORIGINS')

# ---------------------------------------------------------------------------
# Public address of this server, for links in emails (SOS tracking)
# ---------------------------------------------------------------------------
SITE_URL = os.getenv('SITE_URL', 'http://127.0.0.1:8000').rstrip('/')

# ---------------------------------------------------------------------------
# RideShare business rules (all configurable)
# ---------------------------------------------------------------------------
RIDESHARE = {
    # OTP (email only)
    'OTP_LENGTH': 6,
    'OTP_EXPIRY_MINUTES': 5,
    'OTP_MAX_ATTEMPTS': 5,
    'OTP_RESEND_COOLDOWN_SECONDS': 60,

    # Uploads
    'MAX_IMAGE_SIZE_MB': 1,

    # Fare numbers (fuel price, mileage…) live in the admin: Rides › Fare settings.
    'AVERAGE_SPEED_KMH': 30,      # used when the client does not send a duration

    # Posting a ride
    'MIN_DEPARTURE_LEAD_MINUTES': 15,   # so passengers have time to find and book it
    'MAX_DEPARTURE_DAYS': 30,
    'MAX_REPEATS': 14,                  # extra days for a repeated ride

    # Search & booking
    'SEARCH_RADIUS_KM': 3,        # how close a stop must be to the searched point
    'SAVED_ROUTE_KM': 1.5,        # a ride this close to both ends of a saved route fits it
    'SAVED_ROUTE_MINUTES': 60,    # and leaves this close to its time
    'MAX_SAVED': 10,              # saved routes, and safe places, per person
    'SAFE_PLACE_KM': 0.3,         # this close to a safe place counts as arrived
    'NEARBY_KM': 100,             # rides shown around the user's position
    'BOOKING_REQUEST_TIMEOUT_MINUTES': 30,  # each side must reply within this time
    'BOOKING_MAX_OFF_ROUTE_KM': 0.5,        # pickup/drop-off must be this close to the route
    'VERIFICATION_SLA_HOURS': 24,

    # Late cancellations of a confirmed booking: a pause, never money
    'LATE_CANCEL_HOURS': 2,             # this close to departure counts as late
    'CANCEL_GRACE_MINUTES': 10,         # free right after the booking was confirmed
    'PASSENGER_PAUSE_HOURS': 24,        # no new bookings
    'DRIVER_PAUSE_HOURS': 72,           # no new rides; people relied on the driver

    # Pickup code & ride start
    'START_WINDOW_MINUTES': 30,         # a ride can start this long before departure
    'PICKUP_CODE_LENGTH': 6,
    'PICKUP_CODE_EXPIRY_MINUTES': 10,
    'PICKUP_CODE_MAX_ATTEMPTS': 3,
    'LIVE_MAX_DELAY_HOURS': 3,          # live map stays open for rides that leave late
    'ARRIVED_RADIUS_KM': 0.15,          # "your driver is here" notification

    # Drop-off: a warning, never a block, because real trips end early or late
    'DROP_NEAR_KM': 0.7,                # this close to the drop-off is fine
    'DROP_FAR_KM': 2,                   # the admin sees a driver ending it this far away
    'DROP_UNDO_MINUTES': 10,

    # Payment after the ride (cash or straight to the driver's bank)
    'PAYMENT_REMINDER_HOURS': 3,        # remind whoever has not answered, again and again
    'CHAT_HOURS_AFTER_RIDE': 24,        # e.g. for something left in the car
    'CHAT_MESSAGES_PER_MINUTE': 60,
    'PAYMENT_REVIEW_HOURS': 24,         # then an admin looks at it
    # Safety watch (document: FR-16.8, FR-16.9). Hours count from the expected arrival.
    'LATE_ASK_HOURS': 0.5,              # ask the person first
    'LATE_PASSENGER_CONTACT_HOURS': 2,  # then email the emergency contact
    'LATE_DRIVER_CONTACT_HOURS': 3,
    'LATE_ADMIN_HOURS': 12,             # then the admin takes over
    'OFF_ROUTE_KM': 2,
    'MAX_PLAUSIBLE_KMH': 130,

    # Disputes
    'DISPUTE_DAYS': 14,                 # how long after a ride a problem can be reported
    'DISPUTE_APPEAL_DAYS': 7,
    'DISPUTE_ANSWER_HOURS': 48,         # no answer: the admin decides without it
    'REMINDER_MINUTES': 10,             # "your ride leaves soon" notification
}
