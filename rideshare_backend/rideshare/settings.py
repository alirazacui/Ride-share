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
DATABASES = {
    'default': {
        'ENGINE': 'django.db.backends.sqlite3',
        'NAME': BASE_DIR / 'db.sqlite3',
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
DEFAULT_FROM_EMAIL = os.getenv('DEFAULT_FROM_EMAIL', 'RideShare <no-reply@rideshare.local>')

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
    'REFRESH_TOKEN_LIFETIME': timedelta(days=int(os.getenv('JWT_REFRESH_DAYS', 7))),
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

    # Search & booking
    'SEARCH_RADIUS_KM': 3,        # how close a stop must be to the searched point
    'BOOKING_REQUEST_TIMEOUT_MINUTES': 30,  # each side must reply within this time
    'BOOKING_MAX_OFF_ROUTE_KM': 0.5,        # pickup/drop-off must be this close to the route
    'VERIFICATION_SLA_HOURS': 24,
}
