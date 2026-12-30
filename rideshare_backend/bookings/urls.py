from rest_framework.routers import DefaultRouter

from .views import (
    BlockViewSet, BookingRequestViewSet, BookingViewSet, PaymentViewSet, ReviewViewSet,
)

router = DefaultRouter()
router.register('bookings/requests', BookingRequestViewSet, basename='booking-request')
router.register('bookings', BookingViewSet, basename='booking')
router.register('payments', PaymentViewSet, basename='payment')
router.register('blocks', BlockViewSet, basename='block')
router.register('reviews', ReviewViewSet, basename='review')

urlpatterns = router.urls
