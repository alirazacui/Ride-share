from rest_framework.routers import DefaultRouter

from .views import BookingRequestViewSet, BookingViewSet

router = DefaultRouter()
router.register('bookings/requests', BookingRequestViewSet, basename='booking-request')
router.register('bookings', BookingViewSet, basename='booking')

urlpatterns = router.urls
