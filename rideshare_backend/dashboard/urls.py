from django.urls import path

from . import views

app_name = 'dashboard'

urlpatterns = [
    path('', views.overview, name='overview'),
    path('login/', views.login_view, name='login'),
    path('logout/', views.logout_view, name='logout'),
    path('search/', views.search, name='search'),

    path('verifications/', views.users, name='users'),
    path('users/new/', views.user_create, name='user-create'),
    path('users/<int:pk>/', views.user_detail, name='user'),
    path('users/<int:pk>/<slug:action>/', views.user_action, name='user-action'),

    path('vehicles/', views.vehicles, name='vehicles'),
    path('vehicles/<int:pk>/<slug:action>/', views.vehicle_action, name='vehicle-action'),

    path('rides/', views.rides, name='rides'),
    path('rides/<int:pk>/', views.ride_detail, name='ride'),
    path('live/', views.live, name='live'),
    path('live/data/', views.live_data, name='live-data'),
    path('live/data/<int:pk>/', views.live_route, name='live-route'),
    path('bookings/', views.bookings, name='bookings'),
    path('bookings/<int:pk>/chat/', views.chat, name='chat'),

    path('payments/', views.payments, name='payments'),
    path('payments/<int:pk>/<slug:action>/', views.payment_action, name='payment-action'),
    path('ratings/', views.ratings, name='ratings'),
    path('ratings/<int:pk>/remove/', views.rating_remove, name='rating-remove'),

    path('disputes/', views.disputes, name='disputes'),
    path('disputes/<int:pk>/<slug:action>/', views.dispute_action, name='dispute-action'),
    path('support/', views.support, name='support'),
    path('support/<int:pk>/reply/', views.support_reply, name='support-reply'),
    path('assistant/<int:pk>/teach/', views.teach, name='teach'),
    path('safety/', views.safety, name='safety'),
    path('safety/<int:pk>/close/', views.safety_close, name='safety-close'),

    path('sos/', views.sos, name='sos'),
    path('sos/open/', views.sos_open, name='sos-open'),
    path('sos/<int:pk>/<slug:action>/', views.sos_action, name='sos-action'),

    path('blacklist/', views.blacklist, name='blacklist'),
    path('blacklist/<int:pk>/remove/', views.blacklist_remove, name='blacklist-remove'),

    path('emails/', views.emails, name='emails'),
    path('emails/preview/<slug:key>/', views.email_preview, name='email-preview'),
    path('emails/<slug:key>/', views.email_edit, name='email'),
    path('emails/<slug:key>/reset/', views.email_reset, name='email-reset'),
    path('emails/<slug:key>/test/', views.email_test, name='email-test'),

    path('settings/', views.fare_settings, name='settings'),
    path('reports/', views.reports, name='reports'),
]
