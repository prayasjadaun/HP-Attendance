from django.conf import settings
from django.db import models


class ApiLog(models.Model):
    """One API call: a request the app made to us (incoming), or a call we
    made to a vendor's API (outgoing). Passwords / tokens are masked."""

    DIRECTION_IN = 'incoming'
    DIRECTION_OUT = 'outgoing'
    DIRECTION_CHOICES = [
        (DIRECTION_IN, 'Incoming (app -> us)'),
        (DIRECTION_OUT, 'Outgoing (us -> vendor)'),
    ]

    direction = models.CharField(max_length=10, choices=DIRECTION_CHOICES, default=DIRECTION_IN)
    method = models.CharField(max_length=10)
    path = models.CharField(max_length=500)  # path for incoming, full URL for outgoing
    query = models.TextField(blank=True)
    status_code = models.PositiveSmallIntegerField(null=True, blank=True)
    duration_ms = models.PositiveIntegerField(default=0)
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL, related_name='+'
    )
    company = models.ForeignKey(
        'organization.Company', null=True, blank=True, on_delete=models.SET_NULL, related_name='+'
    )
    # Which integration made an outgoing call.
    integration_id = models.PositiveIntegerField(null=True, blank=True)
    ip_address = models.GenericIPAddressField(null=True, blank=True)
    user_agent = models.CharField(max_length=255, blank=True)
    request_body = models.TextField(blank=True)
    response_body = models.TextField(blank=True)
    error = models.TextField(blank=True)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['company', '-created_at']),
            models.Index(fields=['status_code']),
        ]

    def __str__(self):
        return f'{self.method} {self.path} {self.status_code}'
