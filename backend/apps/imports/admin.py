from django.contrib import admin

from .models import ImportBatch


@admin.register(ImportBatch)
class ImportBatchAdmin(admin.ModelAdmin):
    list_display = ['created_at', 'company', 'kind', 'file_name', 'status', 'created_by']
    list_filter = ['kind', 'status', 'company']
    readonly_fields = ['data', 'result']
