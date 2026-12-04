/// -- Who is signing in from the start screen.
enum LoginRole {
  admin('admin', 'Admin'),
  administration('administration', 'Administration');

  const LoginRole(this.value, this.label);
  final String value;
  final String label;

  static LoginRole fromValue(String? value) =>
      LoginRole.values.firstWhere((e) => e.value == value, orElse: () => LoginRole.admin);
}

/// -- How the signed-in user relates to the library that is open.
enum LibraryRole {
  owner('owner'),
  staff('staff'),

  /// Administration looking at a library for support (read-only).
  support('support');

  const LibraryRole(this.value);
  final String value;

  static LibraryRole fromValue(String? value) =>
      LibraryRole.values.firstWhere((e) => e.value == value, orElse: () => LibraryRole.staff);
}

/// -- What a staff login may do. The same keys are checked in Supabase RLS and RPCs.
enum StaffPermission {
  addMembers('add_members', 'Add members', 'can_add_members'),
  editMembers('edit_members', 'Edit member details and lockers', 'can_edit_members'),
  collectFees('collect_fees', 'Collect fees and renew plans', 'can_collect_fees'),
  editFees('edit_fees', 'Change fees', 'can_edit_fees'),
  assignSeats('assign_seats', 'Assign / unassign seats and shifts', 'can_assign_seats'),
  sendAnnouncements('send_announcements', 'Send announcements and reminders', 'can_send_announcements'),
  manageExpenses('manage_expenses', 'Manage expenses and salaries', 'can_manage_expenses'),
  viewInsights('view_insights', 'See revenue and insights', 'can_view_insights'),
  markAttendance('mark_attendance', 'Mark attendance', 'can_mark_attendance'),
  deleteMembers('delete_members', 'Delete members (move to Bin)', 'can_delete_members');

  const StaffPermission(this.value, this.label, this.column);
  final String value;
  final String label;

  /// Column in the library_staff table.
  final String column;
}

enum Gender {
  male('male', 'Male'),
  female('female', 'Female'),
  other('other', 'Other');

  const Gender(this.value, this.label);
  final String value;
  final String label;

  static Gender fromValue(String? value) =>
      Gender.values.firstWhere((e) => e.value == value, orElse: () => Gender.other);
}

enum PaymentMethod {
  cash('cash', 'Cash'),
  upi('upi', 'UPI'),
  other('other', 'Other');

  const PaymentMethod(this.value, this.label);
  final String value;
  final String label;

  static PaymentMethod fromValue(String? value) =>
      PaymentMethod.values.firstWhere((e) => e.value == value, orElse: () => PaymentMethod.other);
}

/// -- Member list filters.
enum MemberFilter {
  /// Checked in today (QR, manual or biometric). The default.
  present('Present'),
  active('Active'),
  all('All'),
  expired('Expired'),
  expiringSoon('Expiring soon'),
  unassigned('Unassigned');

  const MemberFilter(this.label);
  final String label;
}

enum MemberStatus {
  active('Active'),
  expiringSoon('Expiring soon'),
  expired('Expired');

  const MemberStatus(this.label);
  final String label;
}

/// -- How a subscription plan is priced (set by Administration).
enum PricingType {
  fixed('fixed', 'Fixed price'),
  basePlusSeat('base_plus_seat', 'Base price + per extra seat'),
  slab('slab', 'Seat-range slabs');

  const PricingType(this.value, this.label);
  final String value;
  final String label;

  static PricingType fromValue(String? value) =>
      PricingType.values.firstWhere((e) => e.value == value, orElse: () => PricingType.fixed);
}

/// -- Plan lengths, in months. Subscription plans can have a price for each.
const planDurations = [1, 3, 6, 12];

String durationLabel(int months) => switch (months) {
  1 => 'Monthly',
  3 => 'Quarterly',
  6 => '6 months',
  12 => '1 year',
  _ => '$months months',
};

/// -- Expense categories every library starts with (custom ones are added per library).
const presetExpenseCategories = ['Rent', 'Electricity', 'Internet', 'Maintenance', 'Water', 'Cleaning', 'Staff salary'];
