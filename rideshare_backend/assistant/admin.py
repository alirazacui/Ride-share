from django.contrib import admin

from .models import Question


@admin.register(Question)
class QuestionAdmin(admin.ModelAdmin):
    """Read what people ask, then add good examples to data/questions.txt."""

    list_display = ('text', 'topic', 'right_topic', 'confidence', 'helped', 'created_at')
    list_filter = ('helped', 'topic')
    search_fields = ('text',)
    readonly_fields = ('user', 'text', 'topic', 'confidence', 'helped', 'created_at')

    def has_add_permission(self, request):
        return False
