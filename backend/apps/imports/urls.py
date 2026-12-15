from django.urls import path

from . import views

urlpatterns = [
    path('', views.history),
    path('employees/template/', views.employees_template),
    path('employees/preview/', views.employees_preview),
    path('employees/<int:pk>/preview/', views.employees_repreview),
    path('essl/preview/', views.essl_preview),
    path('essl/<int:pk>/preview/', views.essl_repreview),
    path('<int:pk>/confirm/', views.confirm),
    path('<int:pk>/cancel/', views.cancel),
]
