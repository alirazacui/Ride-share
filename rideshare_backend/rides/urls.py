from rest_framework.routers import DefaultRouter

from .views import (
    BrowseRideViewSet, LiveRideViewSet, MyRideViewSet, SafePlaceViewSet, SavedRouteViewSet,
)

router = DefaultRouter()
router.register('rides/browse', BrowseRideViewSet, basename='ride-browse')
router.register('rides/mine', MyRideViewSet, basename='my-ride')
router.register('rides/live', LiveRideViewSet, basename='live-ride')
router.register('saved-routes', SavedRouteViewSet, basename='saved-route')
router.register('safe-places', SafePlaceViewSet, basename='safe-place')

urlpatterns = router.urls
