from datetime import date

from django.db.models import Count, Max
from django.utils import timezone
from rest_framework import status, viewsets
from rest_framework.decorators import (
    action,
    api_view,
    authentication_classes,
    permission_classes,
)
from rest_framework.exceptions import PermissionDenied
from rest_framework.permissions import AllowAny
from rest_framework.response import Response

from apps.organization.tenancy import CompanyViewSetMixin

from . import service
from .connectors import ConnectorError, available
from .models import Integration, RawPunch
from .serializers import IntegrationSerializer, RawPunchSerializer


def _bad(msg, code=status.HTTP_400_BAD_REQUEST):
    return Response({'detail': msg}, status=code)


class IntegrationViewSet(CompanyViewSetMixin, viewsets.ModelViewSet):
    serializer_class = IntegrationSerializer

    def get_queryset(self):
        return Integration.objects.filter(company=self.company)

    def perform_create(self, serializer):
        from apps.subscription.services import subscription_of

        sub = subscription_of(self.company)
        if sub is not None and not sub.has_feature('biometric'):
            raise PermissionDenied(
                f'Biometric devices are not part of the {sub.plan.name} plan. '
                'Upgrade to Growth or Business to connect one.'
            )
        serializer.save(company=self.company)

    def destroy(self, request, *args, **kwargs):
        # Keep the punch history: switch off instead of deleting.
        integ = self.get_object()
        if integ.punches.exists():
            integ.is_active = False
            integ.save(update_fields=['is_active'])
        else:
            integ.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)

    @action(detail=False, methods=['get'])
    def providers(self, request):
        return Response([
            {
                'key': c.key,
                'label': c.label,
                'description': c.description,
                'supports_pull': c.supports_pull,
                'supports_webhook': c.supports_webhook,
                'config_fields': [
                    {'name': f.name, 'label': f.label, 'required': f.required,
                     'secret': f.secret, 'help': f.help, 'kind': f.kind}
                    for f in c.config_fields
                ],
            }
            for c in available()
        ])

    @action(detail=True, methods=['post'])
    def test(self, request, pk=None):
        integ = self.get_object()
        try:
            integ.connector().test_connection()
        except ConnectorError as e:
            return Response({'ok': False, 'detail': str(e)})
        except Exception as e:  # vendor code bug
            return Response({'ok': False, 'detail': f'{e.__class__.__name__}: {e}'})
        return Response({'ok': True, 'detail': 'Connection works.'})

    @action(detail=True, methods=['post'])
    def sync(self, request, pk=None):
        integ = self.get_object()
        if not integ.is_active:
            return _bad('This integration is switched off.')
        if not integ.connector().supports_pull:
            return _bad('Punches for this one come from file imports, not a sync.')
        try:
            result = service.sync(integ)
        except ConnectorError as e:
            return _bad(str(e), status.HTTP_502_BAD_GATEWAY)
        return Response(result.as_dict())

    @action(detail=True, methods=['get'])
    def unmapped(self, request, pk=None):
        """Vendor IDs with punches but no matching employee. Set one of these
        as an employee's biometric ID to link them."""
        integ = self.get_object()
        rows = (
            integ.punches.filter(employee__isnull=True)
            .values('external_employee_id')
            .annotate(punches=Count('id'), last_punch_at=Max('punched_at'))
            .order_by('-last_punch_at')[:500]
        )
        return Response(list(rows))

    @action(detail=True, methods=['get'])
    def punches(self, request, pk=None):
        """Raw punches, newest first. ?date=YYYY-MM-DD&employee=<id>"""
        integ = self.get_object()
        qs = integ.punches.select_related('employee')
        p = request.query_params
        if p.get('date'):
            try:
                day = date.fromisoformat(p['date'])
            except ValueError:
                return _bad('date must be YYYY-MM-DD.')
            start, end = service._day_bounds(day, timezone.get_current_timezone())
            qs = qs.filter(punched_at__gte=start, punched_at__lt=end)
        if p.get('employee', '').isdigit():
            qs = qs.filter(employee_id=int(p['employee']))
        return Response(RawPunchSerializer(qs[:300], many=True).data)


@api_view(['POST'])
@authentication_classes([])
@permission_classes([AllowAny])
def webhook(request, token):
    """Vendors that push punches call this URL (the token is the secret)."""
    integ = (
        Integration.objects.select_related('company')
        .filter(webhook_token=token, is_active=True, company__is_active=True)
        .first()
    )
    if integ is None:
        return _bad('Unknown webhook.', status.HTTP_404_NOT_FOUND)
    connector = integ.connector()
    if not connector.supports_webhook:
        return _bad('This provider does not push data.')
    try:
        punches = list(connector.parse_webhook(request))
    except ConnectorError as e:
        return _bad(str(e))
    except (KeyError, TypeError, ValueError) as e:
        return _bad(f'Bad payload: {e}')
    result = service.ingest(integ, punches)
    now = timezone.now()
    Integration.objects.filter(pk=integ.pk).update(
        last_run_at=now, last_success_at=now, last_status=Integration.STATUS_OK, last_error=''
    )
    return Response(result.as_dict())
