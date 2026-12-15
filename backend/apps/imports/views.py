"""Upload -> preview -> confirm.

POST /api/imports/employees/preview/   file           -> batch id + rows
GET  /api/imports/employees/template/                 -> .xlsx template
POST /api/imports/essl/preview/        file, use_direction (default true)
POST /api/imports/employees/{id}/preview/  edits {row: {field: value}}, skip [rows]
                                       -> fix rows in the preview, preview again
POST /api/imports/essl/{id}/preview/   mappings, day_edits {key: [{at, type}] | null}
                                       -> preview again with links / fixed days
POST /api/imports/{id}/confirm/        employees: update_existing
                                       essl: exclude [keys], mappings {device id: employee id},
                                             replace_manual
POST /api/imports/{id}/cancel/
GET  /api/imports/                     recent imports
"""

from django.http import HttpResponse
from django.utils import timezone
from rest_framework import status
from rest_framework.decorators import api_view, parser_classes
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.response import Response

from apps.organization.tenancy import company_of

from . import employees, essl
from .models import ImportBatch
from .reader import ImportFileError

MAX_FILE_BYTES = 15 * 1024 * 1024


def _bad(msg, code=status.HTTP_400_BAD_REQUEST):
    return Response({'detail': msg}, status=code)


def _upload(request):
    f = request.FILES.get('file')
    if f is None:
        raise ImportFileError('Choose a file to import.')
    if f.size > MAX_FILE_BYTES:
        raise ImportFileError('The file is larger than 15 MB. Split it into smaller files.')
    return f.name, f.read()


def _flag(value, default=False):
    if value in (None, ''):
        return default
    return str(value).lower() in ('1', 'true', 'yes', 'on')


def _batch(request, pk, kind=None):
    qs = ImportBatch.objects.filter(company=company_of(request), pk=pk)
    if kind:
        qs = qs.filter(kind=kind)
    return qs.first()


def _batch_json(b):
    return {
        'id': b.id,
        'kind': b.kind,
        'file_name': b.file_name,
        'status': b.status,
        'result': b.result,
        'created_at': b.created_at,
        'applied_at': b.applied_at,
        'created_by': b.created_by.username if b.created_by else None,
    }


# --------------------------------------------------------------- employees
@api_view(['GET'])
def employees_template(request):
    res = HttpResponse(
        employees.template_xlsx(),
        content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    )
    res['Content-Disposition'] = 'attachment; filename="employees_template.xlsx"'
    return res


@api_view(['POST'])
@parser_classes([MultiPartParser, FormParser])
def employees_preview(request):
    company = company_of(request)
    try:
        name, content = _upload(request)
        data = employees.parse(name, content)
        preview = employees.preview(company, data)
    except ImportFileError as e:
        return _bad(str(e))
    batch = ImportBatch.objects.create(
        company=company, kind=ImportBatch.KIND_EMPLOYEES, file_name=name[:255], data=data,
        created_by=request.user,
    )
    return Response({'batch': _batch_json(batch), **preview})


# -------------------------------------------------------------------- eSSL
@api_view(['POST'])
@parser_classes([MultiPartParser, FormParser])
def essl_preview(request):
    company = company_of(request)
    try:
        name, content = _upload(request)
        parsed = essl.parse(name, content, use_direction=_flag(request.data.get('use_direction'), True))
        data = essl.to_json(parsed)
        preview = essl.preview(company, data)
    except ImportFileError as e:
        return _bad(str(e))
    batch = ImportBatch.objects.create(
        company=company, kind=ImportBatch.KIND_ESSL, file_name=name[:255], data=data,
        created_by=request.user,
    )
    return Response({'batch': _batch_json(batch), **preview})


@api_view(['POST'])
@parser_classes([JSONParser])
def essl_repreview(request, pk):
    """Preview again after linking device IDs to employees in the app."""
    batch = _batch(request, pk, ImportBatch.KIND_ESSL)
    if batch is None:
        return _bad('Import not found.', status.HTTP_404_NOT_FOUND)
    if batch.status != ImportBatch.STATUS_PREVIEW:
        return _bad('This file was already imported or cancelled. Upload it again.')
    try:
        mappings = essl.resolve_mappings(batch.company, request.data.get('mappings'))
        data = batch.data
        if request.data.get('day_edits') is not None:
            data = essl.edit_days(data, request.data['day_edits'])
        preview = essl.preview(batch.company, data, mappings)
    except ImportFileError as e:
        return _bad(str(e))
    if data is not None and request.data.get('day_edits') is not None:
        batch.data = data
        batch.save(update_fields=['data'])
    return Response({'batch': _batch_json(batch), **preview})


@api_view(['POST'])
@parser_classes([JSONParser])
def employees_repreview(request, pk):
    """Fix rows (edit cells / skip rows) and preview again."""
    batch = _batch(request, pk, ImportBatch.KIND_EMPLOYEES)
    if batch is None:
        return _bad('Import not found.', status.HTTP_404_NOT_FOUND)
    if batch.status != ImportBatch.STATUS_PREVIEW:
        return _bad('This file was already imported or cancelled. Upload it again.')
    try:
        data = employees.edit(batch.data, request.data.get('edits'), request.data.get('skip'))
        preview = employees.preview(batch.company, data)
    except ImportFileError as e:
        return _bad(str(e))
    batch.data = data
    batch.save(update_fields=['data'])
    return Response({'batch': _batch_json(batch), **preview})


# ------------------------------------------------------------------ common
@api_view(['POST'])
@parser_classes([JSONParser])
def confirm(request, pk):
    batch = _batch(request, pk)
    if batch is None:
        return _bad('Import not found.', status.HTTP_404_NOT_FOUND)
    if batch.status != ImportBatch.STATUS_PREVIEW:
        return _bad('This file was already imported or cancelled. Upload it again.')
    company = batch.company
    d = request.data
    try:
        if batch.kind == ImportBatch.KIND_EMPLOYEES:
            result = employees.apply(company, batch.data, update_existing=_flag(d.get('update_existing'), True))
        else:
            exclude = d.get('exclude') or []
            if not isinstance(exclude, list):
                return _bad('exclude must be a list.')
            result = essl.apply(
                company,
                batch.data,
                exclude=exclude,
                mappings=essl.resolve_mappings(company, d.get('mappings')),
                replace_manual=_flag(d.get('replace_manual')),
            )
    except ImportFileError as e:
        return _bad(str(e))
    batch.status = ImportBatch.STATUS_DONE
    batch.result = result
    batch.applied_at = timezone.now()
    batch.save(update_fields=['status', 'result', 'applied_at'])
    return Response({'batch': _batch_json(batch), 'result': result})


@api_view(['POST'])
def cancel(request, pk):
    batch = _batch(request, pk)
    if batch is None:
        return _bad('Import not found.', status.HTTP_404_NOT_FOUND)
    if batch.status == ImportBatch.STATUS_PREVIEW:
        batch.status = ImportBatch.STATUS_CANCELLED
        batch.data = {}  # parsed rows are not needed any more
        batch.save(update_fields=['status', 'data'])
    return Response(_batch_json(batch))


@api_view(['GET'])
def history(request):
    qs = ImportBatch.objects.filter(company=company_of(request)).select_related('created_by')[:30]
    return Response([_batch_json(b) for b in qs])
