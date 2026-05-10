class SessionUser {
  const SessionUser({
    required this.id,
    required this.email,
    required this.displayName,
  });

  factory SessionUser.fromJson(Map<String, dynamic> json) {
    return SessionUser(
      id: json['id'].toString(),
      email: json['email'].toString(),
      displayName: json['displayName'].toString(),
    );
  }

  final String id;
  final String email;
  final String displayName;
}

class SessionState {
  const SessionState({
    required this.isAuthenticated,
    this.user,
    this.isLoading = false,
  });

  const SessionState.guest()
      : isAuthenticated = false,
        user = null,
        isLoading = false;

  final bool isAuthenticated;
  final SessionUser? user;
  final bool isLoading;

  SessionState copyWith({
    bool? isAuthenticated,
    SessionUser? user,
    bool? clearUser,
    bool? isLoading,
  }) {
    return SessionState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      user: clearUser == true ? null : user ?? this.user,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}
