from rest_framework.routers import DefaultRouter

from .views import BrowseRideViewSet, LiveRideViewSet, MyRideViewSet

router = DefaultRouter()
router.register('rides/browse', BrowseRideViewSet, basename='ride-browse')
router.register('rides/mine', MyRideViewSet, basename='my-ride')
router.register('rides/live', LiveRideViewSet, basename='live-ride')

urlpatterns = router.urls
