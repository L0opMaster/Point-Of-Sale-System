import '../models/employee_model.dart';

/// The Employees screen's salary sort — a single chip that cycles through
/// three states on each tap: [none] (the list exactly as loaded) ->
/// [ascending] (lowest salary first) -> [descending] (highest salary
/// first) -> back to [none]. Same "click a spreadsheet column header"
/// feel, just one column since salary is the only sortable value here.
///
/// Sorting only re-orders — it never hides an employee. Employees that tie
/// on salary keep their current relative order (see [apply]'s stable
/// tie-break), same convention as [CustomerSort]/[ItemSort].
enum EmployeeSalarySort {
  none,
  ascending,
  descending;

  /// The state after tapping the chip once more.
  EmployeeSalarySort get next => switch (this) {
        EmployeeSalarySort.none => EmployeeSalarySort.ascending,
        EmployeeSalarySort.ascending => EmployeeSalarySort.descending,
        EmployeeSalarySort.descending => EmployeeSalarySort.none,
      };

  /// [employees] re-ordered by [baseSalary]. Returns [employees] itself,
  /// untouched, for [none].
  List<EmployeeResponse> apply(List<EmployeeResponse> employees) {
    if (this == EmployeeSalarySort.none) return employees;

    // Dart's List.sort isn't stable, so remember each employee's current
    // position and use it as the tie-break.
    final indexed = [
      for (var i = 0; i < employees.length; i++)
        (index: i, employee: employees[i]),
    ];

    indexed.sort((a, b) {
      final c = this == EmployeeSalarySort.ascending
          ? a.employee.baseSalary.compareTo(b.employee.baseSalary)
          : b.employee.baseSalary.compareTo(a.employee.baseSalary);
      return c != 0 ? c : a.index.compareTo(b.index);
    });

    return [for (final e in indexed) e.employee];
  }
}
