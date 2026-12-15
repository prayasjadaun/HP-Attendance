import time

from django.core.management.base import BaseCommand
from django.utils import timezone

from apps.integrations import service
from apps.integrations.connectors import ConnectorError
from apps.integrations.models import Integration


class Command(BaseCommand):
    help = (
        'Pull new punches from every vendor integration that is due.\n'
        '  sync_integrations            one pass (run from cron every minute)\n'
        '  sync_integrations --loop     keep running (e.g. under systemd / supervisor)'
    )

    def add_arguments(self, parser):
        parser.add_argument('--loop', action='store_true')
        parser.add_argument('--every', type=int, default=60, help='Seconds between passes with --loop.')
        parser.add_argument('--id', type=int, help='Only this integration, even if not due.')

    def handle(self, *args, **o):
        while True:
            self._pass(o.get('id'))
            if not o['loop']:
                return
            time.sleep(max(10, o['every']))

    def _pass(self, only_id):
        now = timezone.now()
        qs = Integration.objects.filter(is_active=True, company__is_active=True).select_related('company')
        if only_id:
            qs = qs.filter(pk=only_id)
        for integ in qs:
            if not only_id and not integ.is_due(now):
                continue
            label = f'[{integ.company}] {integ.name or integ.provider}'
            if not integ.connector().supports_pull:
                continue
            try:
                r = service.sync(integ, now)
            except ConnectorError as e:
                self.stderr.write(f'{label}: {e}')
                continue
            self.stdout.write(
                f'{label}: {r.new} new / {r.received} received, '
                f'{r.unmapped} unmapped, {r.days_updated} day(s) updated'
            )
