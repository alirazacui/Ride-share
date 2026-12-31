from drf_spectacular.utils import extend_schema
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from . import ride_request, services
from .answers import CHIPS, START
from .models import Question, Ticket
from .serializers import (
    AnswerSerializer, AskSerializer, FeedbackSerializer, TicketSerializer, TicketWriteSerializer,
)


class AssistantViewSet(viewsets.GenericViewSet):
    """Questions to the assistant, answered by our own trained model."""

    queryset = Question.objects.none()
    serializer_class = AskSerializer
    permission_classes = (IsAuthenticated,)

    def get_queryset(self):
        return Question.objects.filter(user=self.request.user)

    @action(detail=False, methods=['get'])
    def suggestions(self, request):
        return Response({'suggestions': [CHIPS[t] for t in START]})

    @extend_schema(responses=AnswerSerializer)
    @action(detail=False, methods=['post'])
    def ask(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        return Response(services.ask(request.user, serializer.validated_data['text']))

    @extend_schema(responses={200: dict})
    @action(detail=False, methods=['post'], url_path='ride-details')
    def ride_details(self, request):
        """Reads places, time and seats from a sentence, for the ride being created."""
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        return Response(ride_request.read(serializer.validated_data['text']))

    @extend_schema(request=FeedbackSerializer, responses={204: None})
    @action(detail=True, methods=['post'])
    def feedback(self, request, pk=None):
        question = self.get_object()
        serializer = FeedbackSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        question.helped = serializer.validated_data['helped']
        question.save(update_fields=['helped'])
        return Response(status=status.HTTP_204_NO_CONTENT)


class SupportViewSet(mixins.ListModelMixin, mixins.RetrieveModelMixin, viewsets.GenericViewSet):
    """Conversations with our team. POST writes to the running one, or starts one."""

    queryset = Ticket.objects.none()
    serializer_class = TicketSerializer
    permission_classes = (IsAuthenticated,)

    def get_queryset(self):
        return Ticket.objects.filter(user=self.request.user).prefetch_related('messages')

    @extend_schema(request=TicketWriteSerializer, responses={201: TicketSerializer})
    def create(self, request):
        serializer = TicketWriteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        ticket = services.write_to_team(request.user, serializer.validated_data['text'])
        return Response(TicketSerializer(ticket).data, status=status.HTTP_201_CREATED)
