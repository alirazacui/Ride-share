from django.db import migrations, models


def move_to_base_fare(apps, schema_editor):
    """
    Settings still at the old defaults (min 50, round to 10) move to the new
    ones. Numbers an admin already changed are left alone.
    """
    FareSettings = apps.get_model('rides', 'FareSettings')
    FareSettings.objects.filter(min_fare=50, rounding=10).update(min_fare=30, rounding=5)


class Migration(migrations.Migration):

    dependencies = [
        ('rides', '0002_faresettings'),
    ]

    operations = [
        migrations.AddField(
            model_name='faresettings',
            name='base_fare',
            field=models.PositiveIntegerField(
                default=30,
                help_text='Starting charge per seat (PKR); the distance cost is added to it'),
        ),
        migrations.AlterField(
            model_name='faresettings',
            name='min_fare',
            field=models.PositiveIntegerField(default=30, help_text='Lowest fare per seat (PKR)'),
        ),
        migrations.AlterField(
            model_name='faresettings',
            name='rounding',
            field=models.PositiveSmallIntegerField(
                default=5, help_text='Round fares to this (PKR)'),
        ),
        migrations.RunPython(move_to_base_fare, migrations.RunPython.noop),
    ]
