import logging
import time

from django.conf import settings

from . import api_log

console = logging.getLogger('api')


class ApiLogMiddleware:
    """Logs every /api/ request into ApiLog.

    Settings (all optional):
      API_LOG_ENABLED = True
      API_LOG_RESPONSES = 'errors'   # 'all' | 'errors' | 'none'
      API_LOG_MAX_BODY = 4000        # characters kept per body
      API_LOG_CONSOLE = DEBUG        # also print one line per request to the terminal
    """

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        if not getattr(settings, 'API_LOG_ENABLED', True) or not request.path.startswith('/api/'):
            return self.get_response(request)

        content_type = request.META.get('CONTENT_TYPE', '')
        try:
            raw = request.body if 'json' in content_type else b''
        except Exception:
            raw = b''
        started = time.monotonic()
        response = self.get_response(request)
        duration = int((time.monotonic() - started) * 1000)

        # DRF sets request.user during the view (token auth).
        user = getattr(request, 'user', None)
        user_id = user.pk if user is not None and user.is_authenticated else None
        company_id = None
        if user_id:
            try:
                company_id = user.membership.company_id
            except Exception:  # user without a company
                pass

        mode = getattr(settings, 'API_LOG_RESPONSES', 'errors')
        response_body = ''
        if mode == 'all' or (mode == 'errors' and response.status_code >= 400):
            res_type = response.get('Content-Type', '')
            if 'json' in res_type and not getattr(response, 'streaming', False):
                response_body = api_log.body_text(response.content, res_type)

        if getattr(settings, 'API_LOG_CONSOLE', settings.DEBUG):
            _print(request, response, duration, user, content_type, raw, response_body)

        api_log.write(
            direction='incoming',
            method=request.method,
            path=api_log.mask_path(request.path)[:500],
            query=api_log.mask_query(request.META.get('QUERY_STRING', '')),
            status_code=response.status_code,
            duration_ms=duration,
            user_id=user_id,
            company_id=company_id,
            ip_address=_client_ip(request),
            user_agent=request.META.get('HTTP_USER_AGENT', '')[:255],
            request_body=api_log.body_text(raw, content_type) if raw else '',
            response_body=response_body,
        )
        return response


def _print(request, response, duration, user, content_type, raw, response_body):
    """One terminal line per request; request / error bodies are masked."""
    who = user.get_username() if user is not None and user.is_authenticated else '-'
    line = f'{request.method} {api_log.mask_path(request.path)} -> {response.status_code} ({duration} ms) user={who}'
    sent = ''
    if raw:
        sent = api_log.body_text(raw, content_type)
    elif 'multipart' in content_type:
        files = ', '.join(f'{f.name} ({f.size} bytes)' for f in request.FILES.values())
        sent = f'<files: {files}>' if files else ''
    if sent:
        line += f'\n    sent: {sent[:500]}'
    if response.status_code >= 400:
        got = response_body or api_log.body_text(getattr(response, 'content', b''), response.get('Content-Type', ''))
        if got:
            line += f'\n    got:  {got[:800]}'
        console.warning(line)
    else:
        console.info(line)


def _client_ip(request):
    forwarded = request.META.get('HTTP_X_FORWARDED_FOR')
    ip = forwarded.split(',')[0].strip() if forwarded else request.META.get('REMOTE_ADDR')
    return ip or None
