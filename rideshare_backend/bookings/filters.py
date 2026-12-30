import django_filters

from .models import Booking, Review


class BookingFilter(django_filters.FilterSet):
    """`?section=upcoming` (requested, accepted, in progress) or `?section=past`."""

    UPCOMING = (Booking.Status.REQUESTED, Booking.Status.ACCEPTED, Booking.Status.IN_PROGRESS)

    section = django_filters.ChoiceFilter(
        choices=(('upcoming', 'Upcoming'), ('past', 'Past')), method='filter_section')

    class Meta:
        model = Booking
        fields = ('status', 'trip')

    def filter_section(self, queryset, name, value):
        if value == 'upcoming':
            return queryset.filter(status__in=self.UPCOMING).order_by('trip__departure_time')
        return queryset.exclude(status__in=self.UPCOMING).order_by('-trip__departure_time')


class ReviewFilter(django_filters.FilterSet):
    user = django_filters.NumberFilter(field_name='reviewee')
    role = django_filters.ChoiceFilter(
        choices=(('driver', 'Driver'), ('passenger', 'Passenger')), method='filter_role')

    class Meta:
        model = Review
        fields = ()

    def filter_role(self, queryset, name, value):
        return queryset.filter(reviewee_role=value.upper())
