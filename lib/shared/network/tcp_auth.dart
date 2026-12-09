import 'dart:async';

import 'server_client.dart';

/// Các typedef giữ tương thích với cấu trúc Auth hiện có của MOD-05
/// nhưng toàn bộ xác thực được gửi qua TCP Raw Socket tới Dart Server.
typedef FirebaseAuth = TcpAuthClient;
typedef User = AppUser;
typedef UserCredential = TcpUserCredential;
typedef FirebaseAuthException = TcpAuthException;
typedef FirebaseException = TcpAuthException;

class TcpAuthException implements Exception {
  final String code;
  final String? message;

  const TcpAuthException({required this.code, this.message});

  @override
  String toString() => 'TcpAuthException($code): ${message ?? ''}';
}

class TcpAuthCredential {
  final String email;
  final String password;

  const TcpAuthCredential({required this.email, required this.password});
}

class EmailAuthProvider {
  static TcpAuthCredential credential({
    required String email,
    required String password,
  }) =>
      TcpAuthCredential(email: email, password: password);
}

class AppUser {
  AppUser({
    required this.uid,
    this.email,
    this.displayName,
    this.photoURL,
    this.phoneNumber,
    this.emailVerified = true,
  });

  final String uid;
  final String? email;
  String? displayName;
  String? photoURL;
  final String? phoneNumber;
  bool emailVerified;

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      uid: (json['uid'] ?? '').toString(),
      email: json['email']?.toString(),
      displayName: json['displayName']?.toString(),
      photoURL: json['photoURL']?.toString(),
      phoneNumber: json['phoneNumber']?.toString(),
      emailVerified: json['emailVerified'] != false,
    );
  }

  Future<void> updateDisplayName(String? value) async {
    try {
      await ServerClient.instance.executeCommand(
        command: 'AUTH_UPDATE_DISPLAY_NAME',
        payload: {
          'op': 'AUTH_UPDATE_USER',
          'uid': uid,
          'displayName': value,
        },
      );
      displayName = value;
      TcpAuthClient.instance._notifyUser(this);
    } on PostgrestException catch (e) {
      throw TcpAuthException(
        code: e.code ?? 'update-failed',
        message: e.message,
      );
    }
  }

  Future<void> updatePhotoURL(String? value) async {
    try {
      await ServerClient.instance.executeCommand(
        command: 'AUTH_UPDATE_PHOTO_URL',
        payload: {
          'op': 'AUTH_UPDATE_USER',
          'uid': uid,
          'photoURL': value,
        },
      );
      photoURL = value;
      TcpAuthClient.instance._notifyUser(this);
    } on PostgrestException catch (e) {
      throw TcpAuthException(
        code: e.code ?? 'update-failed',
        message: e.message,
      );
    }
  }

  Future<void> sendEmailVerification() async {}

  Future<void> reload() async {
    emailVerified = true;
  }

  Future<void> reauthenticateWithCredential(TcpAuthCredential cred) async {
    try {
      await ServerClient.instance.executeCommand(
        command: 'AUTH_REAUTHENTICATE',
        payload: {
          'op': 'AUTH_SIGN_IN',
          'email': cred.email,
          'password': cred.password,
        },
      );
    } on PostgrestException catch (e) {
      throw TcpAuthException(
        code: e.code ?? 'wrong-password',
        message: e.message,
      );
    }
  }

  Future<void> updatePassword(String newPassword) async {
    try {
      await ServerClient.instance.executeCommand(
        command: 'AUTH_CHANGE_PASSWORD',
        payload: {
          'op': 'AUTH_CHANGE_PASSWORD',
          'uid': uid,
          'currentPassword': TcpAuthClient.instance._lastPassword ?? '',
          'newPassword': newPassword,
        },
      );
      TcpAuthClient.instance._lastPassword = newPassword;
    } on PostgrestException catch (e) {
      throw TcpAuthException(
        code: e.code ?? 'password-change-failed',
        message: e.message,
      );
    }
  }
}

class TcpUserCredential {
  final AppUser? user;
  const TcpUserCredential({required this.user});
}

/// Quản lý phiên đăng nhập qua gói tin TCP Socket tới Dart Server.
class TcpAuthClient {
  TcpAuthClient._();

  static final TcpAuthClient instance = TcpAuthClient._();

  AppUser? _currentUser;
  String? _lastPassword;
  Timer? _presenceTimer;
  final StreamController<AppUser?> _authController =
      StreamController<AppUser?>.broadcast();

  AppUser? get currentUser => _currentUser;

  Stream<AppUser?> authStateChanges() async* {
    yield _currentUser;
    yield* _authController.stream;
  }

  void _notifyUser(AppUser? user) {
    _currentUser = user;
    if (!_authController.isClosed) {
      _authController.add(user);
    }
  }

  Future<TcpUserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final raw = await ServerClient.instance.executeCommand(
        command: 'AUTH_SIGN_IN',
        payload: {
          'op': 'AUTH_SIGN_IN',
          'email': email,
          'password': password,
        },
      );
      final user = AppUser.fromJson(Map<String, dynamic>.from(raw as Map));
      _lastPassword = password;
      _notifyUser(user);
      _startPresenceHeartbeat(user.uid);
      return TcpUserCredential(user: user);
    } on PostgrestException catch (e) {
      throw TcpAuthException(
        code: e.code ?? 'invalid-credential',
        message: e.message,
      );
    }
  }

  Future<TcpUserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final raw = await ServerClient.instance.executeCommand(
        command: 'AUTH_REGISTER',
        payload: {
          'op': 'AUTH_REGISTER',
          'email': email,
          'password': password,
        },
      );
      final user = AppUser.fromJson(Map<String, dynamic>.from(raw as Map));
      _lastPassword = password;
      _notifyUser(user);
      _startPresenceHeartbeat(user.uid);
      return TcpUserCredential(user: user);
    } on PostgrestException catch (e) {
      throw TcpAuthException(
        code: e.code ?? 'registration-failed',
        message: e.message,
      );
    }
  }

  Future<void> sendPasswordResetEmail({required String email}) async {
    try {
      await ServerClient.instance.executeCommand(
        command: 'AUTH_RESET_PASSWORD',
        payload: {
          'op': 'AUTH_RESET_PASSWORD',
          'email': email,
        },
      );
    } on PostgrestException catch (e) {
      throw TcpAuthException(
        code: e.code ?? 'user-not-found',
        message: e.message,
      );
    }
  }

  Future<void> signOut() async {
    final uid = _currentUser?.uid;
    _presenceTimer?.cancel();
    _presenceTimer = null;
    if (uid != null) {
      // Logout must never be blocked by a slow/disconnected server. Presence
      // is best-effort; clear the local session immediately.
      unawaited(
        ServerClient.instance
            .rpc('presence_offline', params: {'uid': uid})
            .catchError((_) => null),
      );
    }
    _lastPassword = null;
    _notifyUser(null);
  }

  /// Re-establishes the server-side identity when the TCP socket was
  /// reconnected after a server restart or a transient network failure.
  Future<void> reauthenticateCurrentSession() async {
    final user = _currentUser;
    final password = _lastPassword;
    if (user == null || user.email == null || password == null) {
      throw const TcpAuthException(
        code: 'UNAUTHENTICATED',
        message: 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
      );
    }
    final raw = await ServerClient.instance.executeCommand(
      command: 'AUTH_SIGN_IN',
      payload: {
        'op': 'AUTH_SIGN_IN',
        'email': user.email,
        'password': password,
      },
    );
    final refreshed = AppUser.fromJson(Map<String, dynamic>.from(raw as Map));
    _currentUser = refreshed;
    _startPresenceHeartbeat(refreshed.uid);
  }

  void _startPresenceHeartbeat(String uid) {
    _presenceTimer?.cancel();
    unawaited(ServerClient.instance.rpc('presence_heartbeat', params: {'uid': uid}).catchError((_) => null));
    _presenceTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      unawaited(ServerClient.instance.rpc('presence_heartbeat', params: {'uid': uid}).catchError((_) => null));
    });
  }
}
