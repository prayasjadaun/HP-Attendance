from datetime import timedelta

from django.core.management.base import BaseCommand
from django.utils import timezone

from apps.core.models import ApiLog


class Command(BaseCommand):
    help = 'Delete API logs older than N days (default 30). Run daily from cron.'

    def add_arguments(self, parser):
        parser.add_argument('--days', type=int, default=30)

    def handle(self, *args, **o):
        cutoff = timezone.now() - timedelta(days=o['days'])
        n, _ = ApiLog.objects.filter(created_at__lt=cutoff).delete()
        self.stdout.write(self.style.SUCCESS(f'Deleted {n} log(s) older than {o["days"]} days.'))
