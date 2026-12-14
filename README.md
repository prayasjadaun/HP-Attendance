# HP Attendance

Admin-only attendance tracker. Admin opens an employee and slides to punch them in / out.

- `backend/` — Django + DRF API
- `attendance_app/` — Flutter app (Android + iOS)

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
.venv/bin/python manage.py seed_demo        # admin / admin123 + 6 demo employees
.venv/bin/python manage.py runserver 0.0.0.0:8000
.venv/bin/python manage.py test attendance  # tests
```
Create a real admin: `.venv/bin/python manage.py createsuperuser`. Django admin: http://127.0.0.1:8000/admin/

## App
```bash
cd attendance_app
flutter run                                   # simulator / emulator
flutter run --dart-define=API_URL=http://<your-mac-ip>:8000/api   # real phone on same Wi-Fi
```

## API
| Method | Path | |
|---|---|---|
| POST | /api/auth/login/ | token (staff users only) |
| GET | /api/dashboard/?date=YYYY-MM-DD | today's stats + every employee |
| CRUD | /api/employees/ | DELETE deactivates |
| POST | /api/employees/{id}/punch-in/ , punch-out/ | optional `time: "HH:MM"` |
| PUT/DELETE | /api/employees/{id}/attendance/YYYY-MM-DD/ | fix times / leave / absent / clear |
| GET | /api/employees/{id}/report/?month=YYYY-MM | day-by-day + summary |
| GET | /api/reports/monthly/?month=YYYY-MM | all employees summary |
| GET | /api/reports/monthly/export/?month=YYYY-MM | Excel (4 sheets) |
| CRUD | /api/holidays/ | |
| GET/PUT | /api/settings/ | office timings |
