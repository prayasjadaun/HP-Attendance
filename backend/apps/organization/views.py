from django.contrib.auth import authenticate
from rest_framework import status
from rest_framework.authtoken.models import Token
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import AllowAny
from rest_framework.response import Response

from .models import CompanyMember
from .serializers import CompanySerializer
from .tenancy import company_of, membership_of


def user_json(user):
    member = user.membership
    return {
        'id': user.id,
        'username': user.username,
        'name': user.get_full_name() or user.username,
        'role': member.role,
        'company': {'id': member.company_id, 'name': member.company.name},
    }


@api_view(['POST'])
@permission_classes([AllowAny])
def login(request):
    user = authenticate(
        username=request.data.get('username', '').strip(),
        password=request.data.get('password', ''),
    )
    if user is None:
        return Response(
            {'detail': 'Invalid username or password.'}, status=status.HTTP_400_BAD_REQUEST
        )
    if membership_of(user) is None:
        return Response(
            {'detail': 'This account is not linked to an active company.'},
            status=status.HTTP_403_FORBIDDEN,
        )
    token, _ = Token.objects.get_or_create(user=user)
    return Response({'token': token.key, 'user': user_json(user)})


@api_view(['GET'])
def me(request):
    return Response(user_json(request.user))


@api_view(['POST'])
def logout(request):
    Token.objects.filter(user=request.user).delete()
    return Response(status=status.HTTP_204_NO_CONTENT)


@api_view(['GET', 'PUT'])
def company_profile(request):
    company = company_of(request)
    if request.method == 'PUT':
        if request.user.membership.role == CompanyMember.ROLE_MANAGER:
            return Response(
                {'detail': 'Only the owner or an admin can edit the company.'},
                status=status.HTTP_403_FORBIDDEN,
            )
        ser = CompanySerializer(company, data=request.data, partial=True)
        ser.is_valid(raise_exception=True)
        ser.save()
    return Response(CompanySerializer(company).data)
