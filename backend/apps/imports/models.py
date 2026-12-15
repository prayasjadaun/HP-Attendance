from django.conf import settings
from django.db import models

from apps.organization.models import Company


class ImportBatch(models.Model):
    """One uploaded file: parsed on upload (preview), applied on confirm."""

    KIND_EMPLOYEES = 'employees'
    KIND_ESSL = 'essl'
    KIND_CHOICES = [
        (KIND_EMPLOYEES, 'Employees (Excel)'),
        (KIND_ESSL, 'eSSL attendance logs'),
    ]
    STATUS_PREVIEW = 'preview'
    STATUS_DONE = 'done'
    STATUS_CANCELLED = 'cancelled'
    STATUS_CHOICES = [
        (STATUS_PREVIEW, 'Waiting for confirm'),
        (STATUS_DONE, 'Imported'),
        (STATUS_CANCELLED, 'Cancelled'),
    ]

    company = models.ForeignKey(Company, on_delete=models.CASCADE, related_name='import_batches')
    kind = models.CharField(max_length=12, choices=KIND_CHOICES)
    file_name = models.CharField(max_length=255)
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default=STATUS_PREVIEW)
    # Parsed rows / punches, kept between preview and confirm.
    data = models.JSONField(default=dict, blank=True)
    # What confirm did.
    result = models.JSONField(default=dict, blank=True)
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name='+'
    )
    created_at = models.DateTimeField(auto_now_add=True)
    applied_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-created_at']
        verbose_name_plural = 'Import batches'

    def __str__(self):
        return f'{self.company} {self.get_kind_display()} {self.file_name}'
