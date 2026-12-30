from rest_framework.routers import DefaultRouter

from .views import AssistantViewSet, SupportViewSet

router = DefaultRouter()
router.register('assistant', AssistantViewSet, basename='assistant')
router.register('support', SupportViewSet, basename='support')

urlpatterns = router.urls
