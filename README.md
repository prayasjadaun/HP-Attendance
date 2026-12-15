# HP Attendance

Multi-company attendance tracker. A company admin opens an employee and slides to punch them in / out, or punches arrive from the company's biometric / face device vendor.

- `backend/` — Django + DRF API
- `attendance_app/` — Flutter app (iOS only)

## Backend apps (`backend/apps/`)
| App | What it holds |
|---|---|
| `core` | `ApiLog`: every `/api/` request (incoming) and every vendor API call (outgoing); passwords / tokens / API keys masked |
| `organization` | `Company`, `CompanyMember` (owner / admin / manager), login, company profile. Every API call only sees its user's company |
| `subscription` | `Plan` (price, employee limit, features), `Subscription` (trial / active / expired ...). Plans are set in Django admin |
| `employees` | `Employee`, `Attendance`, `AttendanceBreak`, `Leave`, `LeaveType`, `Holiday`, `OfficeSettings` (Django label stays `attendance`, so tables are unchanged) |
| `integrations` | Vendor connectors, `Integration` (per company), `RawPunch` (punches as received), sync + day building |

Companies: `python manage.py create_company "Acme Pvt Ltd" --username acme --password secret` (14-day trial), or Django admin. Add a login to a company: `create_company --add-to <id> --username hr1 --password ... --role admin`.

Data that existed before companies is in the company **My Company** (rename it in Django admin or `PUT /api/company/`); its subscription is active with no limits.

## Biometric integrations
- A connector per vendor in `apps/integrations/connectors/`. To add a vendor copy `example_vendor.py`, fill in the API calls, import it in `connectors/__init__.py`. Nothing else changes.
- Pull vendors: `python manage.py sync_integrations` from cron every minute (or `--loop`). Push vendors: they POST to the integration's `webhook_url`.
- Employees are matched by **Biometric ID** (employee field), else by emp code. Unmatched IDs are listed at `/api/integrations/{id}/unmapped/`.
- Day rules: duplicates within 2 min dropped; without punch types, punches alternate in → break → back → out; a day edited in the app is never overwritten.
- `demo` connector (DEBUG only) produces fake punches for testing.
- Logs: `python manage.py prune_api_logs --days 30` daily.

## Rules
- Office 09:00 – 18:00, grace till 09:15. Punch in after 09:15 = **Late** (late minutes counted from 09:00).
- Worked < 4.5 h = **Half day**. After 18:00 = overtime.
- Holidays and weekly off (Sunday) are not counted as absent.
- Past working day with no record = **Absent** (from joining date, or the day the employee was added).
- All of these can be changed in the app's Settings tab.

## Backend
```bash
cd backend
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python manage.py migrate
.venv/bin/python manage.py seed_demo        # admin / admin123 + Demo Company + 6 employees
.venv/bin/python manage.py seed_demo --history   # + 6 weeks of fake punches & leaves
.venv/bin/python manage.py runserver 0.0.0.0:8000
.venv/bin/python manage.py test apps        # tests
```
Create a real admin: `.venv/bin/python manage.py createsuperuser`. Django admin: http://127.0.0.1:8000/admin/

## App
```bash
cd attendance_app
flutter run                                   # simulator / emulator
```
Real iPhone: run the server with `runserver 0.0.0.0:8000`, then on the login screen tap **Server** and enter your Mac's Wi-Fi IP.

- iOS 26+: native Liquid Glass tab bar; older iOS: frosted pill nav (same as Housy Inspect).
- Tab icons for the native bar are PNGs in `assets/nav/` — re-render with `flutter test tool/render_nav_icons_test.dart`.
- PDFs are built on the phone (`lib/services/pdf_report_service.dart`) with the bundled Plus Jakarta Sans font.

## Leaves
- Leave types with yearly quota (CL 12, SL 6, EL 15, LWP unlimited) — editable in Settings.
- A leave counts only working days (weekly offs + holidays skipped); half-day = 0.5.
- Balance and overlap are checked; full-day leave blocks punch-in until cancelled.

## API
| Method | Path | |
|---|---|---|
| POST | /api/auth/login/ | token (staff users only) |
| GET | /api/dashboard/?date=YYYY-MM-DD | today's stats + every employee |
| CRUD | /api/employees/ | DELETE deactivates |
| POST | /api/employees/{id}/punch-in/ , punch-out/ | optional `time: "HH:MM"` |
| PUT/DELETE | /api/employees/{id}/attendance/YYYY-MM-DD/ | fix times / leave / absent / clear |
| GET | /api/employees/{id}/report/?month=YYYY-MM | day-by-day + summary |
| GET | /api/reports/?from=&to= (or ?month=) | all employees summary, `&days=true` for daily rows |
| GET | /api/reports/export/?from=&to= | Excel (4 sheets) |
| CRUD | /api/leave-types/ | |
| GET/POST | /api/leaves/ , POST /api/leaves/preview/ , POST /api/leaves/{id}/cancel/ | |
| GET | /api/employees/{id}/leave-balance/?year= | |
| CRUD | /api/holidays/ | |
| GET/PUT | /api/settings/ | office timings |
| GET/PUT | /api/company/ | company profile |
| GET | /api/subscription/ , /api/subscription/plans/ | current plan, usage, days left |
| CRUD | /api/integrations/ | `GET providers/`, `POST {id}/test/`, `POST {id}/sync/`, `GET {id}/unmapped/`, `GET {id}/punches/?date=` |
| POST | /api/integrations/hook/{token}/ | vendor push (no login; token is the secret) |
