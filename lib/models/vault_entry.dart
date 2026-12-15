class VaultEntry {
  const VaultEntry({
    this.id,
    required this.title,
    required this.username,
    required this.password,
    required this.category,
    required this.icon,
    required this.color,
  });
  final String? id;
  final String title;
  final String username;
  final String password;
  final String category;
  final String icon;
  final int color;
}
