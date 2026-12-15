"""Which company a request works on.

Every logged-in app user is a CompanyMember of exactly one company; all data
the API reads or writes is limited to that company.
"""

from rest_framework.permissions import BasePermission


def membership_of(user):
    if not user or not user.is_authenticated:
        return None
    try:
        member = user.membership
    except Exception:  # RelatedObjectDoesNotExist
        return None
    if not member.company.is_active:
        return None
    return member


def company_of(request):
    """The request user's company (views run behind IsCompanyMember)."""
    cached = getattr(request, '_company', None)
    if cached is None:
        cached = request.user.membership.company
        request._company = cached
    return cached


class IsCompanyMember(BasePermission):
    message = 'Your account is not linked to an active company.'

    def has_permission(self, request, view):
        return membership_of(request.user) is not None


class CompanyViewSetMixin:
    """For viewsets: gives serializers the request's company and saves new
    rows into it."""

    @property
    def company(self):
        return company_of(self.request)

    def get_serializer_context(self):
        return {**super().get_serializer_context(), 'company': self.company}

    def perform_create(self, serializer):
        serializer.save(company=self.company)
