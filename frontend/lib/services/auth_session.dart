class AuthSession {
  AuthSession._();

  static String? token;
  static String? financialYearId;
  static String? financialYearName;
  static Map<String, dynamic> user = {};

  static Map<String, String> get requestHeaders => {
    if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
    if (financialYearId != null && financialYearId!.isNotEmpty)
      'X-Financial-Year-Id': financialYearId!,
  };

  static bool get isAdministrator => (user['roles'] as List? ?? const []).any(
    (role) => '$role'.toLowerCase() == 'administrator',
  );

  static void clear() {
    token = null;
    financialYearId = null;
    financialYearName = null;
    user = {};
  }
}
