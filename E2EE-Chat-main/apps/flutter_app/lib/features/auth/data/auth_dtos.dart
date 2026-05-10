import '../../../core/auth/session_state.dart';

class LoginRequestDto {
  const LoginRequestDto({
    required this.email,
    required this.password,
  });

  final String email;
  final String password;

  Map<String, dynamic> toJson() => {
        'email': email,
        'password': password,
      };
}

class RegisterRequestDto {
  const RegisterRequestDto({
    required this.email,
    required this.displayName,
    required this.deviceName,
    required this.password,
  });

  final String email;
  final String displayName;
  final String deviceName;
  final String password;

  Map<String, dynamic> toJson() => {
        'email': email,
        'displayName': displayName,
        'deviceName': deviceName,
        'password': password,
      };
}

SessionUser userFromData(Map<String, dynamic> data) {
  final user = data['user'];
  if (user is Map<String, dynamic>) {
    return SessionUser.fromJson(user);
  }
  throw const FormatException('Missing user object');
}
