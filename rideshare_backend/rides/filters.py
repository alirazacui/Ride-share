import django_filters

from .models import Trip


class MyRideFilter(django_filters.FilterSet):
    """`?section=upcoming` (scheduled or in progress) or `?section=past`."""

    PAST = (Trip.Status.COMPLETED, Trip.Status.CANCELLED)

    section = django_filters.ChoiceFilter(
        choices=(('upcoming', 'Upcoming'), ('past', 'Past')), method='filter_section')

    class Meta:
        model = Trip
        fields = ('status',)

    def filter_section(self, queryset, name, value):
        if value == 'past':
            return queryset.filter(status__in=self.PAST)
        # Soonest first, so the next ride is on top.
        return queryset.exclude(status__in=self.PAST).order_by('departure_time')
