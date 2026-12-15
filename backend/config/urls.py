from django.contrib import admin
from django.urls import include, path

urlpatterns = [
    path('admin/', admin.site.urls),
    path('api/', include('apps.organization.urls')),
    path('api/subscription/', include('apps.subscription.urls')),
    path('api/integrations/', include('apps.integrations.urls')),
    path('api/imports/', include('apps.imports.urls')),
    path('api/', include('apps.employees.urls')),
]
