import secrets
from datetime import timedelta

from django.db import models
from django.utils import timezone

from apps.employees.models import Employee
from apps.organization.models import Company


def _new_webhook_token():
    return secrets.token_urlsafe(32)


class Integration(models.Model):
    """One company's connection to a biometric / face attendance vendor."""

    STATUS_NEW = 'new'
    STATUS_OK = 'ok'
    STATUS_ERROR = 'error'
    STATUS_CHOICES = [
        (STATUS_NEW, 'Not synced yet'),
        (STATUS_OK, 'OK'),
        (STATUS_ERROR, 'Error'),
    ]

    company = models.ForeignKey(Company, on_delete=models.CASCADE, related_name='integrations')
    # Key of a connector in integrations.connectors (e.g. 'demo').
    provider = models.CharField(max_length=40)
    name = models.CharField(max_length=100, blank=True)
    # Vendor settings: base URL, API key, device / site id... Never sent back
    # by the API in full (secret fields are masked).
    config = models.JSONField(default=dict, blank=True)
    is_active = models.BooleanField(default=True)
    sync_interval_minutes = models.PositiveSmallIntegerField(default=5)
    # For vendors that push punches to us: POST /api/integrations/hook/<token>/
    webhook_token = models.CharField(max_length=64, unique=True, default=_new_webhook_token)
    # Vendor-specific position (e.g. last log id) a connector may keep.
    cursor = models.CharField(max_length=255, blank=True)
    last_punch_at = models.DateTimeField(null=True, blank=True)
    last_run_at = models.DateTimeField(null=True, blank=True)
    last_success_at = models.DateTimeField(null=True, blank=True)
    last_status = models.CharField(max_length=10, choices=STATUS_CHOICES, default=STATUS_NEW)
    last_error = models.TextField(blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['id']

    def __str__(self):
        return f'{self.company} - {self.name or self.provider}'

    def connector(self):
        from .connectors import get_connector

        return get_connector(self.provider)(self)

    def is_due(self, now=None):
        if self.last_run_at is None:
            return True
        now = now or timezone.now()
        return now - self.last_run_at >= timedelta(minutes=self.sync_interval_minutes)


class RawPunch(models.Model):
    """A punch exactly as the vendor reported it. Never edited; attendance
    days are rebuilt from these."""

    TYPE_IN = 'in'
    TYPE_OUT = 'out'
    TYPE_BREAK_OUT = 'break_out'
    TYPE_BREAK_IN = 'break_in'
    TYPE_UNKNOWN = 'unknown'
    TYPE_CHOICES = [
        (TYPE_IN, 'Punch in'),
        (TYPE_OUT, 'Punch out'),
        (TYPE_BREAK_OUT, 'Break start'),
        (TYPE_BREAK_IN, 'Break end'),
        (TYPE_UNKNOWN, 'Not given'),
    ]

    integration = models.ForeignKey(Integration, on_delete=models.CASCADE, related_name='punches')
    company = models.ForeignKey(Company, on_delete=models.CASCADE, related_name='raw_punches')
    # The employee's ID on the vendor side; matched to Employee.biometric_id
    # (or emp_code when the employee has no biometric ID).
    external_employee_id = models.CharField(max_length=50)
    employee = models.ForeignKey(
        Employee, null=True, blank=True, on_delete=models.SET_NULL, related_name='raw_punches'
    )
    punched_at = models.DateTimeField()
    punch_type = models.CharField(max_length=10, choices=TYPE_CHOICES, default=TYPE_UNKNOWN)
    external_id = models.CharField(max_length=100, blank=True)
    raw = models.JSONField(default=dict, blank=True)
    received_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-punched_at']
        constraints = [
            models.UniqueConstraint(
                fields=['integration', 'external_employee_id', 'punched_at'],
                name='unique_raw_punch',
            )
        ]
        indexes = [
            models.Index(fields=['company', 'employee', 'punched_at']),
            models.Index(fields=['company', 'external_employee_id']),
        ]

    def __str__(self):
        return f'{self.external_employee_id} {self.punched_at:%Y-%m-%d %H:%M} {self.punch_type}'
