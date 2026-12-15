from rest_framework.decorators import api_view
from rest_framework.response import Response

from apps.organization.tenancy import company_of

from .models import Plan
from .serializers import PlanSerializer, SubscriptionSerializer
from .services import subscription_of


@api_view(['GET'])
def current(request):
    sub = subscription_of(company_of(request))
    return Response(SubscriptionSerializer(sub).data if sub else None)


@api_view(['GET'])
def plans(request):
    return Response(PlanSerializer(Plan.objects.filter(is_active=True), many=True).data)
