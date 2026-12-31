from rest_framework import serializers

from .models import Ticket, TicketMessage


class AskSerializer(serializers.Serializer):
    text = serializers.CharField(max_length=300)


class ActionSerializer(serializers.Serializer):
    """A button. Nothing happens before the user taps it."""

    label = serializers.CharField()
    method = serializers.CharField()
    path = serializers.CharField(allow_blank=True)
    data = serializers.DictField(required=False)
    done = serializers.CharField(help_text='Shown afterwards; {0} is the value of `show`')
    sure = serializers.CharField(required=False, help_text='Ask this before sending')
    show = serializers.CharField(required=False, help_text='Field of the reply to display')
    danger = serializers.BooleanField(required=False)


class AnswerSerializer(serializers.Serializer):
    id = serializers.IntegerField()
    topic = serializers.CharField(allow_blank=True)
    text = serializers.CharField()
    screen = serializers.CharField(allow_null=True)
    suggestions = serializers.ListField(child=serializers.CharField())
    rides = serializers.ListField(child=serializers.DictField(), help_text='Rides as cards')
    actions = ActionSerializer(many=True)
    ride = serializers.DictField(required=False, help_text='What a new ride needs, as far as said')


class FeedbackSerializer(serializers.Serializer):
    helped = serializers.BooleanField()


class TicketWriteSerializer(serializers.Serializer):
    text = serializers.CharField(max_length=2000)


class TicketMessageSerializer(serializers.ModelSerializer):
    class Meta:
        model = TicketMessage
        fields = ('id', 'from_team', 'text', 'created_at')
        read_only_fields = fields


class TicketSerializer(serializers.ModelSerializer):
    messages = TicketMessageSerializer(many=True, read_only=True)

    class Meta:
        model = Ticket
        fields = ('id', 'status', 'messages', 'created_at', 'updated_at')
        read_only_fields = fields
