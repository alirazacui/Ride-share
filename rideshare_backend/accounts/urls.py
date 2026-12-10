from django.urls import path
from rest_framework.routers import DefaultRouter
from rest_framework_simplejwt.views import TokenRefreshView

from .views import AuthViewSet, ProfileViewSet

router = DefaultRouter()
router.register('auth', AuthViewSet, basename='auth')

profile = ProfileViewSet.as_view({'get': 'retrieve', 'patch': 'partial_update', 'put': 'update'})

urlpatterns = [
    path('auth/token/refresh/', TokenRefreshView.as_view(), name='token-refresh'),
    path('profile/', profile, name='profile'),
    path('profile/submit/', ProfileViewSet.as_view({'post': 'submit'}), name='profile-submit'),
    path('profile/submit-driver/', ProfileViewSet.as_view({'post': 'submit_driver'}),
         name='profile-submit-driver'),
    path('profile/change-password/', ProfileViewSet.as_view({'post': 'change_password'}),
         name='profile-change-password'),
    *router.urls,
]
