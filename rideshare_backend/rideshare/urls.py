from django.conf import settings
from django.conf.urls.static import static
from django.contrib import admin
from django.urls import include, path
from drf_spectacular.views import SpectacularAPIView, SpectacularSwaggerView

from rides.views import family, family_data
from safety.views import track, track_data

admin.site.site_header = 'RideShare Admin'
admin.site.site_title = 'RideShare Admin'
admin.site.index_title = 'Verification & Management'

api_v1 = [
    path('', include('accounts.urls')),
    path('', include('vehicles.urls')),
    path('', include('rides.urls')),
    path('', include('bookings.urls')),
    path('', include('notifications.urls')),
    path('', include('safety.urls')),
    path('', include('assistant.urls')),
]

urlpatterns = [
    path('admin/', admin.site.urls),
    path('panel/', include('dashboard.urls')),
    path('api/v1/', include(api_v1)),
    path('track/<str:token>/', track, name='track'),
    path('track/<str:token>/data/', track_data, name='track-data'),

    path('ride/<str:token>/', family, name='family'),
    path('ride/<str:token>/data/', family_data, name='family-data'),

    # Interactive API docs (useful while building the Flutter app)
    path('api/schema/', SpectacularAPIView.as_view(permission_classes=[]), name='schema'),
    path('api/docs/', SpectacularSwaggerView.as_view(url_name='schema', permission_classes=[]),
         name='swagger-ui'),
]

if settings.DEBUG:
    urlpatterns += static(settings.MEDIA_URL, document_root=settings.MEDIA_ROOT)
