from django.urls import path
from rest_framework.routers import DefaultRouter

from .views import DisputeViewSet, EmergencyContactViewSet, SOSViewSet

router = DefaultRouter()
router.register('sos', SOSViewSet, basename='sos')
router.register('disputes', DisputeViewSet, basename='dispute')

urlpatterns = [
    path('emergency-contact/', EmergencyContactViewSet.as_view(
        {'get': 'retrieve', 'put': 'update', 'delete': 'destroy'}), name='emergency-contact'),
] + router.urls
