from django.core.management.base import BaseCommand, CommandError

from apps.organization.services import add_member, create_company
from apps.organization.models import Company


class Command(BaseCommand):
    help = (
        'Create a company with its owner login, or add a user to an existing one.\n'
        '  create_company "Acme Pvt Ltd" --username acme --password secret\n'
        '  create_company --add-to 3 --username hr1 --password secret --role admin'
    )

    def add_arguments(self, parser):
        parser.add_argument('name', nargs='?')
        parser.add_argument('--username', required=True)
        parser.add_argument('--password')
        parser.add_argument('--add-to', type=int, help='Existing company id')
        parser.add_argument('--role', default='admin', choices=['owner', 'admin', 'manager'])
        parser.add_argument('--no-trial', action='store_true')

    def handle(self, *args, **o):
        try:
            if o['add_to']:
                company = Company.objects.filter(pk=o['add_to']).first()
                if company is None:
                    raise CommandError('No company with that id.')
                add_member(company, o['username'], o['password'], o['role'])
                self.stdout.write(self.style.SUCCESS(f'Added {o["username"]} to {company}.'))
                return
            if not o['name']:
                raise CommandError('Give a company name, or --add-to <id>.')
            company = create_company(
                o['name'], o['username'], o['password'], trial=not o['no_trial']
            )
        except ValueError as e:
            raise CommandError(str(e)) from e
        self.stdout.write(self.style.SUCCESS(f'Created company #{company.pk} {company.name}.'))
