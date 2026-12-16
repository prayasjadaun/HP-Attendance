import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../services/api_service.dart';

enum EmployeeFilter { all, inOffice, late, notMarked, punchedOut, absent, onLeave, wfh }

class DashboardProvider extends ChangeNotifier {
  final _api = ApiService.instance;

  DateTime date = DateTime.now();
  Dashboard? data;
  bool loading = false;
  String? error;
  String query = '';
  EmployeeFilter filter = EmployeeFilter.all;

  Future<void> load({DateTime? day}) async {
    if (day != null) date = day;
    loading = true;
    error = null;
    notifyListeners();
    try {
      data = await _api.dashboard(date);
    } on ApiException catch (e) {
      error = e.message;
    }
    loading = false;
    notifyListeners();
  }

  void setQuery(String q) {
    query = q;
    notifyListeners();
  }

  void setFilter(EmployeeFilter f) {
    filter = f;
    notifyListeners();
  }

  List<DashboardItem> get visible {
    final items = data?.items ?? const <DashboardItem>[];
    final q = query.trim().toLowerCase();
    return items.where((it) {
      final a = it.attendance;
      final matchesFilter = switch (filter) {
        EmployeeFilter.all => true,
        EmployeeFilter.inOffice => a != null && a.isPresent && a.isInOffice,
        EmployeeFilter.late => a != null && a.isLate,
        EmployeeFilter.notMarked => a == null,
        EmployeeFilter.punchedOut => a != null && a.isPunchedOut,
        EmployeeFilter.absent => a != null && a.status == 'absent',
        EmployeeFilter.onLeave => a != null && !a.isWfh && (a.status == 'leave' || a.leaveCode != null),
        EmployeeFilter.wfh => a != null && a.isWfh,
      };
      if (!matchesFilter) return false;
      if (q.isEmpty) return true;
      final e = it.employee;
      return e.name.toLowerCase().contains(q) ||
          e.empCode.toLowerCase().contains(q) ||
          e.department.toLowerCase().contains(q);
    }).toList();
  }
}
