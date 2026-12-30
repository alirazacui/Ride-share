from rest_framework import serializers

from common.validators import validate_image_file

from . import disputes
from .models import Dispute, DisputeEvent, EmergencyContact, SOSIncident


class EmergencyContactSerializer(serializers.ModelSerializer):
    class Meta:
        model = EmergencyContact
        fields = ('name', 'relation', 'phone', 'email')

    def validate(self, attrs):
        user = self.context['request'].user
        if attrs.get('email', '').lower() == user.email:
            raise serializers.ValidationError(
                {'email': 'Use the email of someone else, not your own.'})
        if attrs.get('phone') and attrs['phone'] == user.phone:
            raise serializers.ValidationError(
                {'phone': 'Use the number of someone else, not your own.'})
        return attrs


class LocationSerializer(serializers.Serializer):
    latitude = serializers.DecimalField(max_digits=9, decimal_places=6, required=False,
                                        allow_null=True, min_value=-90, max_value=90)
    longitude = serializers.DecimalField(max_digits=9, decimal_places=6, required=False,
                                         allow_null=True, min_value=-180, max_value=180)
    accuracy_m = serializers.IntegerField(required=False, allow_null=True, min_value=0,
                                          max_value=1_000_000)

    def validate(self, attrs):
        if (attrs.get('latitude') is None) != (attrs.get('longitude') is None):
            raise serializers.ValidationError('Send latitude and longitude together.')
        return attrs


class SOSCreateSerializer(LocationSerializer):
    device = serializers.CharField(max_length=200, required=False, allow_blank=True, default='')


class SOSProblemSerializer(serializers.Serializer):
    problem = serializers.ChoiceField(choices=SOSIncident.Problem.choices)


class SOSIncidentSerializer(serializers.ModelSerializer):
    share_url = serializers.CharField(read_only=True)

    class Meta:
        model = SOSIncident
        fields = ('id', 'status', 'trip', 'role', 'latitude', 'longitude', 'accuracy_m',
                  'located_at', 'contact_name', 'contact_phone', 'contact_emailed',
                  'problem', 'share_url', 'acknowledged_at', 'closed_at', 'created_at')
        read_only_fields = fields


# ---------------------------------------------------------------------------
# Disputes
# ---------------------------------------------------------------------------
class DisputeAnswerSerializer(serializers.Serializer):
    text = serializers.CharField(max_length=2000)
    image = serializers.ImageField(required=False, validators=[validate_image_file])


class DisputeCreateSerializer(DisputeAnswerSerializer):
    booking = serializers.IntegerField()
    category = serializers.ChoiceField(choices=Dispute.Category.choices)


class DisputeEventSerializer(serializers.ModelSerializer):
    label = serializers.CharField(source='get_action_display', read_only=True)
    is_mine = serializers.SerializerMethodField()

    class Meta:
        model = DisputeEvent
        fields = ('id', 'action', 'label', 'is_mine', 'text', 'image', 'created_at')
        read_only_fields = fields

    def get_is_mine(self, obj) -> bool:
        return obj.actor_id == self.context['request'].user.id


class DisputeSerializer(serializers.ModelSerializer):
    """The dispute as one of the two people may see it."""

    category_label = serializers.CharField(source='get_category_display', read_only=True)
    route = serializers.CharField(source='booking.trip.route.name', read_only=True)
    departure_time = serializers.DateTimeField(source='booking.trip.departure_time',
                                               read_only=True)
    other = serializers.SerializerMethodField()
    is_reporter = serializers.SerializerMethodField()
    must_answer = serializers.SerializerMethodField()
    can_appeal = serializers.SerializerMethodField()
    events = serializers.SerializerMethodField()

    class Meta:
        model = Dispute
        fields = ('id', 'booking', 'category', 'category_label', 'route', 'departure_time',
                  'other', 'is_reporter', 'status', 'decision', 'must_answer', 'can_appeal',
                  'appealed', 'events', 'created_at', 'decided_at')
        read_only_fields = fields

    @property
    def _user(self):
        return self.context['request'].user

    def get_other(self, obj) -> str:
        other = obj.respondent if self.get_is_reporter(obj) else obj.reporter
        return other.full_name

    def get_is_reporter(self, obj) -> bool:
        return obj.reporter_id == self._user.id

    def get_must_answer(self, obj) -> bool:
        return obj.status == Dispute.Status.WAITING and obj.waiting_for == obj.party_of(self._user)

    def get_can_appeal(self, obj) -> bool:
        return disputes.can_appeal(obj, self._user)

    def get_events(self, obj) -> list:
        party = obj.party_of(self._user)
        seen = [e for e in obj.events.all() if e.audience in ('', party)]
        return DisputeEventSerializer(seen, many=True, context=self.context).data
