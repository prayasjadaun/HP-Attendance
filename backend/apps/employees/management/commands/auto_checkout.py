from django.core.management.base import BaseCommand

from apps.employees import auto_checkout


class Command(BaseCommand):
    help = 'Check out everyone still punched in after office end (e.g. run from cron at 18:01).'

    def handle(self, *args, **options):
        n = auto_checkout.run()
        self.stdout.write(self.style.SUCCESS(f'Checked out {n} record(s).'))
