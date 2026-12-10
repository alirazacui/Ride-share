from django.urls import path

from . import views

app_name = 'dashboard'

urlpatterns = [
    path('', views.overview, name='overview'),
    path('login/', views.login_view, name='login'),
    path('logout/', views.logout_view, name='logout'),
    path('search/', views.search, name='search'),

    path('verifications/', views.users, name='users'),
    path('users/<int:pk>/', views.user_detail, name='user'),
    path('users/<int:pk>/<slug:action>/', views.user_action, name='user-action'),

    path('vehicles/', views.vehicles, name='vehicles'),
    path('vehicles/<int:pk>/<slug:action>/', views.vehicle_action, name='vehicle-action'),

    path('rides/', views.rides, name='rides'),
    path('rides/<int:pk>/', views.ride_detail, name='ride'),
    path('bookings/', views.bookings, name='bookings'),

    path('blacklist/', views.blacklist, name='blacklist'),
    path('blacklist/<int:pk>/remove/', views.blacklist_remove, name='blacklist-remove'),

    path('settings/', views.fare_settings, name='settings'),
    path('reports/', views.reports, name='reports'),
]
