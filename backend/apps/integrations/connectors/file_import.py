"""Punches that come from an uploaded eSSL / ZKTeco file (apps.imports).

Never offered in the vendor list and never synced: the import screen
creates it for the company on the first file import.
"""

from . import register
from .base import BaseConnector


@register
class EsslFileConnector(BaseConnector):
    key = 'essl_file'
    label = 'eSSL file import'
    description = 'Punches imported from eSSL / ZKTeco files.'
    supports_pull = False
    hidden = True

    def fetch_punches(self, since, until):
        return []

    def test_connection(self):
        return None
