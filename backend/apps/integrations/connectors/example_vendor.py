"""TEMPLATE for a real vendor. Not registered (not imported in __init__.py).

When a vendor's API docs arrive:
  1. Copy this file to e.g. essl.py and rename the class / key / label.
  2. Fill in config_fields with what the vendor gives each customer
     (base URL, API key, site id, ...). The app shows these as a form.
  3. Implement fetch_punches() (vendor gives a "get logs" API) and/or
     parse_webhook() (vendor pushes punches to us; set supports_webhook).
  4. Map each vendor log to Punch(employee_id, at, type).
  5. Add `from . import essl` at the bottom of connectors/__init__.py.

Storing, de-duplicating, matching employees, breaks, late / half-day rules
and the app screens all work without further changes.
"""

from datetime import datetime

from .base import BaseConnector, ConfigField, ConnectorError, Punch

# Vendor punch codes -> ours. Adjust to the vendor's docs.
TYPE_MAP = {
    '0': 'in',
    '1': 'out',
    '2': 'break_out',
    '3': 'break_in',
}


class ExampleVendorConnector(BaseConnector):
    key = 'example_vendor'
    label = 'Example Vendor'
    description = 'Template only.'
    config_fields = [
        ConfigField('base_url', 'API URL', help='e.g. https://api.vendor.com/v1', kind='url'),
        ConfigField('api_key', 'API key', secret=True),
        ConfigField('site_id', 'Site / company ID on vendor', required=False),
    ]

    def fetch_punches(self, since, until):
        base = self.require('base_url').rstrip('/')
        data = self.http_json(
            'GET',
            f'{base}/attendance/logs',
            params={
                'from': since.isoformat(),
                'to': until.isoformat(),
                'site': self.config.get('site_id', ''),
            },
            headers={'Authorization': f'Bearer {self.require("api_key")}'},
        )
        if not isinstance(data, dict) or 'logs' not in data:
            raise ConnectorError(f'{self.label}: unexpected response.')
        for row in data['logs']:
            yield Punch(
                employee_id=str(row['employee_code']),
                at=datetime.fromisoformat(row['punch_time']),
                type=TYPE_MAP.get(str(row.get('punch_state')), 'unknown'),
                external_id=str(row.get('id', '')),
                raw=row,
            )
