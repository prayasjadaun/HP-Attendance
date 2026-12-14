from django.urls import include, path
from rest_framework.routers import DefaultRouter

from . import views

router = DefaultRouter()
router.register('employees', views.EmployeeViewSet, basename='employee')
router.register('holidays', views.HolidayViewSet, basename='holiday')
router.register('leave-types', views.LeaveTypeViewSet, basename='leave-type')
router.register('leaves', views.LeaveViewSet, basename='leave')

urlpatterns = [
    path('auth/login/', views.login),
    path('auth/me/', views.me),
    path('auth/logout/', views.logout),
    path('dashboard/', views.dashboard),
    path('settings/', views.office_settings),
    path('reports/monthly/', views.monthly_report),
    path('reports/monthly/export/', views.monthly_report_export),
    path('reports/', views.monthly_report),
    path('reports/export/', views.monthly_report_export),
    path('', include(router.urls)),
]
