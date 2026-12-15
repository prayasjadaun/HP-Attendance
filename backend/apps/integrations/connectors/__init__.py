"""Registry of vendor connectors.

When a vendor's API arrives: write a module next to this file (copy
example_vendor.py), decorate the class with @register, and import the module
at the bottom of this file. Nothing else in the system changes.
"""

from django.conf import settings

from .base import BaseConnector, ConfigField, ConnectorError, Punch  # noqa: F401

_REGISTRY = {}


def register(cls):
    if not cls.key:
        raise ValueError(f'{cls.__name__} needs a key.')
    _REGISTRY[cls.key] = cls
    return cls


def get_connector(key):
    try:
        return _REGISTRY[key]
    except KeyError:
        raise ConnectorError(f'Unknown provider "{key}".') from None


def available():
    """Connectors a company can choose (debug-only ones hidden in production)."""
    return [
        c for c in _REGISTRY.values()
        if not c.hidden and (settings.DEBUG or not c.debug_only)
    ]


def is_available(key):
    return any(c.key == key for c in available())


# Vendor modules: import each one here so it registers itself.
from . import demo, file_import  # noqa: E402,F401
