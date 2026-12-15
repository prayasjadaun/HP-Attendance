"""What every vendor connector looks like.

A connector turns one vendor's API into a list of `Punch` objects. It does not
touch Attendance: integrations.service stores the punches and rebuilds the
days. To add a vendor, see example_vendor.py.

Every call made through http_json() is saved in core.ApiLog (outgoing).
"""

import json
import time
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from apps.core.api_log import log_outgoing


class ConnectorError(Exception):
    """Shown to the admin as the integration's last error."""


@dataclass
class ConfigField:
    name: str
    label: str
    required: bool = True
    secret: bool = False
    help: str = ''
    kind: str = 'text'  # text / url / number / bool (how the app shows it)


@dataclass
class Punch:
    employee_id: str  # the employee's ID on the vendor side
    at: datetime  # aware if the vendor gives a zone; naive = office local time
    type: str = 'unknown'  # in / out / break_out / break_in / unknown
    external_id: str = ''  # vendor's log id, if any
    raw: dict = field(default_factory=dict)


class BaseConnector:
    key = ''  # stored in Integration.provider
    label = ''
    description = ''
    config_fields: list = []
    supports_pull = True  # we call the vendor every few minutes
    supports_webhook = False  # the vendor calls us
    debug_only = False  # hidden from the provider list unless DEBUG
    hidden = False  # never offered in the provider list (created by the system)

    def __init__(self, integration):
        self.integration = integration
        self.config = integration.config or {}

    # -- override these ------------------------------------------------
    def fetch_punches(self, since, until):
        """Punches with since < time <= until. Overlap is fine: duplicates
        are dropped when stored."""
        raise NotImplementedError

    def parse_webhook(self, request):
        """Punches from a vendor's push request (DRF request)."""
        raise ConnectorError('This provider does not push data.')

    def test_connection(self):
        """Raise ConnectorError if the settings do not work."""
        if self.supports_pull:
            from django.utils import timezone

            now = timezone.now()
            list(self.fetch_punches(now - timedelta(minutes=5), now))

    # -- helpers for vendor code ----------------------------------------
    def http_json(self, method, url, params=None, body=None, headers=None, timeout=30):
        """Small JSON HTTP client (no extra dependency). Raises ConnectorError."""
        if params:
            url = f'{url}{"&" if "?" in url else "?"}{urlencode(params)}'
        data = None
        hdrs = {'Accept': 'application/json', **(headers or {})}
        if body is not None:
            data = json.dumps(body).encode()
            hdrs.setdefault('Content-Type', 'application/json')
        req = Request(url, data=data, headers=hdrs, method=method)
        started = time.monotonic()
        status_code, text, error = None, '', ''
        try:
            with urlopen(req, timeout=timeout) as res:
                status_code = res.status
                text = res.read().decode('utf-8', 'replace')
        except HTTPError as e:
            status_code = e.code
            text = e.read().decode('utf-8', 'replace')
            error = f'{self.label}: HTTP {e.code} {text[:300]}'.strip()
        except URLError as e:
            error = f'{self.label}: cannot reach server ({e.reason}).'
        except TimeoutError:
            error = f'{self.label}: server did not answer in time.'
        finally:
            log_outgoing(
                self.integration, method, url, status_code,
                int((time.monotonic() - started) * 1000),
                request_body=body, response_text=text, error=error,
            )
        if error:
            raise ConnectorError(error)
        try:
            return json.loads(text) if text else None
        except ValueError as e:
            raise ConnectorError(f'{self.label}: server did not return JSON.') from e

    def require(self, name):
        value = self.config.get(name)
        if isinstance(value, str):
            value = value.strip()
        if not value:
            raise ConnectorError(f'{self.label}: "{name}" is not set.')
        return value
