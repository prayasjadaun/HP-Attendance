from rest_framework import serializers


class CompanyScopedSerializer(serializers.ModelSerializer):
    """Checks per-company uniqueness (the DB constraints include `company`,
    which is not a serializer field, so DRF cannot check them itself).
    Needs context['company'] (CompanyViewSetMixin gives it)."""

    def _company(self):
        return self.context['company']

    def _unique(self, field, value, message):
        qs = self.Meta.model.objects.filter(company=self._company(), **{field: value})
        if self.instance is not None:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise serializers.ValidationError(message)
        return value
