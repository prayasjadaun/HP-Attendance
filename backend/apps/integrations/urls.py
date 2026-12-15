from django.urls import include, path
from rest_framework.routers import DefaultRouter

from . import views

router = DefaultRouter()
router.register('', views.IntegrationViewSet, basename='integration')

urlpatterns = [
    path('hook/<str:token>/', views.webhook),
    path('', include(router.urls)),
]
