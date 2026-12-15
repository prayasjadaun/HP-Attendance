"""Write ApiLog rows. Logging must never break a request, so every write is
wrapped and failures are ignored."""

import json
import logging
import re
from urllib.parse import parse_qsl, urlencode

from django.conf import settings

logger = logging.getLogger(__name__)

SENSITIVE_KEYS = {
    'key', 'password', 'old_password', 'new_password', 'token', 'access_token',
    'refresh_token', 'api_key', 'apikey', 'secret', 'client_secret',
    'authorization', 'config',
}
MASK = '***'
# Webhook URLs carry a secret token: /api/integrations/hook/<token>/
_HOOK_TOKEN = re.compile(r'(/hook/)[^/]+')


def max_body():
    return getattr(settings, 'API_LOG_MAX_BODY', 4000)


def mask_path(path):
    return _HOOK_TOKEN.sub(r'\1' + MASK, path)


def mask_query(query):
    if not query:
        return ''
    pairs = [
        (k, MASK if k.lower() in SENSITIVE_KEYS else v)
        for k, v in parse_qsl(query, keep_blank_values=True)
    ]
    return urlencode(pairs, safe='*')[:2000]


def _mask(value):
    if isinstance(value, dict):
        return {
            k: (MASK if str(k).lower() in SENSITIVE_KEYS else _mask(v)) for k, v in value.items()
        }
    if isinstance(value, list):
        return [_mask(v) for v in value]
    return value


def body_text(raw, content_type=''):
    """Masked, size-limited text of a JSON body ('' for files / binary)."""
    if not raw:
        return ''
    if isinstance(raw, (dict, list)):
        data = raw
    else:
        if content_type and 'json' not in content_type:
            return f'<{content_type or "body"}, {len(raw)} bytes>'
        try:
            data = json.loads(raw)
        except (ValueError, UnicodeDecodeError):
            return f'<not JSON, {len(raw)} bytes>'
    text = json.dumps(_mask(data), ensure_ascii=False, default=str)
    limit = max_body()
    return text if len(text) <= limit else text[:limit] + '…'


def write(**fields):
    from .models import ApiLog

    try:
        ApiLog.objects.create(**fields)
    except Exception:  # never break the caller
        logger.exception('Could not write ApiLog')


def log_outgoing(integration, method, url, status_code, duration_ms, request_body=None,
                 response_text='', error=''):
    if not getattr(settings, 'API_LOG_OUTGOING', True):
        return
    write(
        direction='outgoing',
        method=method,
        path=url.split('?', 1)[0][:500],
        query=mask_query(url.split('?', 1)[1]) if '?' in url else '',
        status_code=status_code,
        duration_ms=duration_ms,
        company_id=getattr(integration, 'company_id', None),
        integration_id=getattr(integration, 'pk', None),
        request_body=body_text(request_body) if request_body is not None else '',
        response_body=body_text(response_text, 'application/json') if response_text else '',
        error=error[:2000],
    )
