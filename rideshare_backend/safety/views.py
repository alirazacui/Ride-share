from django.db.models import Q
from django.http import Http404, JsonResponse
from django.shortcuts import get_object_or_404, render
from django.views.decorators.cache import never_cache
from drf_spectacular.utils import extend_schema
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import NotFound
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from bookings.models import Booking

from . import disputes, services
from .models import Dispute, EmergencyContact, SOSIncident
from .permissions import IsIncidentOwner
from .serializers import (
    DisputeAnswerSerializer, DisputeCreateSerializer, DisputeSerializer,
    EmergencyContactSerializer, LocationSerializer, SOSCreateSerializer, SOSIncidentSerializer,
    SOSProblemSerializer,
)


class EmergencyContactViewSet(mixins.RetrieveModelMixin,
                              mixins.DestroyModelMixin,
                              viewsets.GenericViewSet):
    """The user's emergency contact: GET, PUT (add or replace) and DELETE."""

    serializer_class = EmergencyContactSerializer
    permission_classes = (IsAuthenticated,)

    def get_object(self):
        contact = EmergencyContact.objects.filter(user=self.request.user).first()
        if contact is None:
            raise NotFound({'detail': 'No emergency contact added yet.', 'code': 'no_contact'})
        return contact

    def update(self, request, *args, **kwargs):
        current = EmergencyContact.objects.filter(user=request.user).first()
        serializer = self.get_serializer(current, data=request.data)
        serializer.is_valid(raise_exception=True)
        serializer.save(user=request.user)
        return Response(serializer.data)


class SOSViewSet(mixins.ListModelMixin,
                 mixins.RetrieveModelMixin,
                 mixins.CreateModelMixin,
                 viewsets.GenericViewSet):
    """
    The SOS button. Open to every logged-in user, whatever their profile state:
    an emergency never waits for verification.
    """

    queryset = SOSIncident.objects.none()  # real queryset comes from get_queryset()
    serializer_class = SOSIncidentSerializer
    permission_classes = (IsAuthenticated, IsIncidentOwner)

    def get_queryset(self):
        return SOSIncident.objects.filter(user=self.request.user)

    def get_serializer_class(self):
        return {'create': SOSCreateSerializer, 'location': LocationSerializer,
                'problem': SOSProblemSerializer}.get(
            self.action, SOSIncidentSerializer)

    @extend_schema(responses={201: SOSIncidentSerializer})
    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        incident, created = services.trigger_sos(request.user, data, data['device'])
        return Response(SOSIncidentSerializer(incident).data,
                        status=status.HTTP_201_CREATED if created else status.HTTP_200_OK)

    @extend_schema(responses={200: SOSIncidentSerializer})
    @action(detail=False, methods=['get'])
    def active(self, request):
        """The emergency still open for this user (404 when there is none)."""
        incident = services.active_incident(request.user)
        if incident is None:
            raise NotFound({'detail': 'No active emergency.', 'code': 'no_active_sos'})
        return Response(SOSIncidentSerializer(incident).data)

    @extend_schema(responses={200: SOSIncidentSerializer})
    @action(detail=True, methods=['post'])
    def location(self, request, pk=None):
        """Send a newer position while the emergency is open."""
        incident = self.get_object()
        services.ensure_active(incident)
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        services.update_location(incident, serializer.validated_data)
        return Response(SOSIncidentSerializer(incident).data)

    @extend_schema(request=None, responses={200: SOSIncidentSerializer})
    @action(detail=True, methods=['post'], url_path='mark-safe')
    def mark_safe(self, request, pk=None):
        return Response(SOSIncidentSerializer(services.mark_safe(self.get_object())).data)

    @extend_schema(responses={200: SOSIncidentSerializer})
    @action(detail=True, methods=['post'])
    def problem(self, request, pk=None):
        """Optional, after the alert: who or what is the problem? Only admins see it."""
        incident = self.get_object()
        services.ensure_active(incident)
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        incident.problem = serializer.validated_data['problem']
        incident.save(update_fields=['problem'])
        return Response(SOSIncidentSerializer(incident).data)


class DisputeViewSet(mixins.ListModelMixin,
                     mixins.RetrieveModelMixin,
                     mixins.CreateModelMixin,
                     viewsets.GenericViewSet):
    """Reports the logged-in user made, and those an admin asked them about."""

    queryset = Dispute.objects.none()  # real queryset comes from get_queryset()
    serializer_class = DisputeSerializer
    permission_classes = (IsAuthenticated,)
    parser_classes = (JSONParser, MultiPartParser, FormParser)

    def get_queryset(self):
        return (disputes.visible_to(self.request.user)
                .select_related('booking__trip__route', 'reporter', 'respondent')
                .prefetch_related('events'))

    def get_serializer_class(self):
        return {'create': DisputeCreateSerializer, 'answer': DisputeAnswerSerializer,
                'appeal': DisputeAnswerSerializer}.get(self.action, DisputeSerializer)

    def _respond(self, dispute, code=status.HTTP_200_OK):
        return Response(DisputeSerializer(self.get_queryset().get(pk=dispute.pk),
                                          context=self.get_serializer_context()).data, status=code)

    @extend_schema(responses={201: DisputeSerializer})
    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data, user = serializer.validated_data, request.user
        booking = get_object_or_404(
            Booking.objects.select_related('trip__driver', 'passenger')
            .filter(Q(passenger=user) | Q(trip__driver=user)), pk=data['booking'])
        dispute = disputes.open_dispute(user, booking, data['category'], data['text'],
                                        data.get('image'))
        return self._respond(dispute, status.HTTP_201_CREATED)

    def _write(self, request, service):
        dispute = self.get_object()
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        service(dispute, request.user, **serializer.validated_data)
        return self._respond(dispute)

    @extend_schema(responses={200: DisputeSerializer})
    @action(detail=True, methods=['post'])
    def answer(self, request, pk=None):
        """Answer the question our team asked you."""
        return self._write(request, disputes.answer)

    @extend_schema(responses={200: DisputeSerializer})
    @action(detail=True, methods=['post'])
    def appeal(self, request, pk=None):
        """Ask once for a second look at a decision against you."""
        return self._write(request, disputes.appeal)


# ---------------------------------------------------------------------------
# The link in the SOS email: no login, so it shows as little as possible
# ---------------------------------------------------------------------------
def _private(response):
    response['Referrer-Policy'] = 'no-referrer'  # the address is the key
    response['X-Robots-Tag'] = 'noindex'
    return response


@never_cache
def track(request, token):
    data = services.shared_position(token)
    if data is None:
        raise Http404
    return _private(render(request, 'safety/track.html', {'data': data}))


@never_cache
def track_data(request, token):
    data = services.shared_position(token)
    if data is None:
        raise Http404
    return _private(JsonResponse(data))
