from rest_framework import mixins, status, viewsets
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from accounts.permissions import HasDriverDetails

from .models import Vehicle
from .permissions import IsVehicleOwner
from .serializers import VehicleSerializer


class VehicleViewSet(mixins.ListModelMixin,
                     mixins.RetrieveModelMixin,
                     mixins.CreateModelMixin,
                     mixins.UpdateModelMixin,
                     mixins.DestroyModelMixin,
                     viewsets.GenericViewSet):
    """
    The driver's own vehicles. Requires submitted driver details (license).
    New/changed vehicles must be verified by admin before they can be used in a ride.
    """

    serializer_class = VehicleSerializer
    queryset = Vehicle.objects.none()  # real queryset comes from get_queryset()
    permission_classes = (IsAuthenticated, HasDriverDetails, IsVehicleOwner)
    parser_classes = (JSONParser, MultiPartParser, FormParser)
    filterset_fields = ('status', 'vehicle_type')

    def get_queryset(self):
        return Vehicle.objects.filter(owner=self.request.user, is_active=True)

    def perform_create(self, serializer):
        serializer.save(owner=self.request.user)

    def destroy(self, request, *args, **kwargs):
        vehicle = self.get_object()
        if vehicle.trips.exclude(status__in=('COMPLETED', 'CANCELLED')).exists():
            return Response(
                {'detail': 'This vehicle has upcoming rides. Cancel them first.',
                 'code': 'vehicle_in_use'}, status=status.HTTP_400_BAD_REQUEST)
        if vehicle.trips.exists():
            # Keep history intact: hide instead of deleting.
            vehicle.is_active = False
            vehicle.save(update_fields=['is_active', 'updated_at'])
        else:
            vehicle.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)
