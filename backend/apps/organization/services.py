from django.contrib.auth import get_user_model
from django.db import transaction

from .models import Company, CompanyMember


@transaction.atomic
def create_company(name, owner_username=None, owner_password=None, trial=True, **fields):
    """A ready-to-use company: office settings, default leave types, a
    subscription (trial) and, optionally, an owner login."""
    from apps.employees.models import setup_company_defaults
    from apps.subscription.services import start_trial

    company = Company.objects.create(name=name, **fields)
    setup_company_defaults(company)
    if trial:
        start_trial(company)
    if owner_username:
        add_member(company, owner_username, owner_password, CompanyMember.ROLE_OWNER)
    return company


def add_member(company, username, password=None, role=CompanyMember.ROLE_ADMIN):
    User = get_user_model()
    user = User.objects.filter(username=username).first()
    if user is None:
        user = User.objects.create_user(username=username, password=password)
    elif password:
        user.set_password(password)
        user.save(update_fields=['password'])
    if hasattr(user, 'membership'):
        raise ValueError(f'{username} already belongs to {user.membership.company}.')
    return CompanyMember.objects.create(user=user, company=company, role=role)
