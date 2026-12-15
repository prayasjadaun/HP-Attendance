from rest_framework import serializers

from .connectors import get_connector, is_available
from .models import Integration, RawPunch

MASK = '••••••'


class IntegrationSerializer(serializers.ModelSerializer):
    provider_label = serializers.SerializerMethodField()
    # Write: full settings. Read: secrets masked (see to_representation).
    config = serializers.JSONField(required=False)
    webhook_url = serializers.SerializerMethodField()
    supports_webhook = serializers.SerializerMethodField()
    supports_pull = serializers.SerializerMethodField()
    unmapped_count = serializers.SerializerMethodField()

    class Meta:
        model = Integration
        fields = [
            'id', 'provider', 'provider_label', 'name', 'config', 'is_active',
            'sync_interval_minutes', 'supports_pull', 'supports_webhook', 'webhook_url',
            'last_run_at', 'last_success_at', 'last_punch_at', 'last_status',
            'last_error', 'unmapped_count', 'created_at',
        ]
        read_only_fields = [
            'last_run_at', 'last_success_at', 'last_punch_at', 'last_status',
            'last_error', 'created_at',
        ]

    def _cls(self, obj):
        try:
            return get_connector(obj.provider)
        except Exception:
            return None

    def get_provider_label(self, obj):
        cls = self._cls(obj)
        return cls.label if cls else obj.provider

    def get_supports_webhook(self, obj):
        cls = self._cls(obj)
        return bool(cls and cls.supports_webhook)

    def get_supports_pull(self, obj):
        cls = self._cls(obj)
        return bool(cls and cls.supports_pull)

    def get_webhook_url(self, obj):
        if not self.get_supports_webhook(obj):
            return None
        path = f'/api/integrations/hook/{obj.webhook_token}/'
        request = self.context.get('request')
        return request.build_absolute_uri(path) if request else path

    def get_unmapped_count(self, obj):
        return (
            obj.punches.filter(employee__isnull=True)
            .values('external_employee_id').distinct().count()
        )

    def to_representation(self, obj):
        data = super().to_representation(obj)
        cls = self._cls(obj)
        secrets = {f.name for f in cls.config_fields if f.secret} if cls else set()
        data['config'] = {
            k: (MASK if k in secrets and v else v) for k, v in (obj.config or {}).items()
        }
        return data

    def validate_provider(self, value):
        if self.instance is not None and value != self.instance.provider:
            raise serializers.ValidationError('Provider cannot be changed; add a new integration.')
        if not is_available(value):
            raise serializers.ValidationError('Unknown provider.')
        return value

    def validate_sync_interval_minutes(self, value):
        if not 1 <= value <= 1440:
            raise serializers.ValidationError('Between 1 and 1440 minutes.')
        return value

    def validate(self, attrs):
        provider = attrs.get('provider') or (self.instance and self.instance.provider)
        if not provider:
            raise serializers.ValidationError({'provider': 'Choose a provider.'})
        cls = get_connector(provider)
        incoming = attrs.get('config')
        if incoming is not None and not isinstance(incoming, dict):
            raise serializers.ValidationError({'config': 'Must be an object.'})
        # Merge so the app does not have to send secrets again; a masked
        # value means "unchanged".
        config = dict(self.instance.config if self.instance else {})
        for k, v in (incoming or {}).items():
            if v == MASK:
                continue
            config[k] = v.strip() if isinstance(v, str) else v
        allowed = {f.name for f in cls.config_fields}
        config = {k: v for k, v in config.items() if k in allowed}
        missing = [f.label for f in cls.config_fields if f.required and not config.get(f.name)]
        if missing:
            raise serializers.ValidationError({'config': f'Required: {", ".join(missing)}.'})
        attrs['config'] = config
        return attrs


class RawPunchSerializer(serializers.ModelSerializer):
    employee_name = serializers.CharField(source='employee.name', read_only=True, default=None)

    class Meta:
        model = RawPunch
        fields = [
            'id', 'external_employee_id', 'employee', 'employee_name', 'punched_at',
            'punch_type', 'received_at',
        ]
