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
