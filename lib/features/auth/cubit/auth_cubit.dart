import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:firebase_database/firebase_database.dart';

enum AuthStatus { initial, loading, authenticated, unauthenticated }

class AuthState {
  final AuthStatus status;
  final String? errorMessage;
  final String? role;
  final String? userId;

  const AuthState({
    this.status = AuthStatus.initial,
    this.errorMessage,
    this.role,
    this.userId,
  });

  AuthState copyWith({
    AuthStatus? status,
    String? errorMessage,
    String? role,
    String? userId,
  }) {
    return AuthState(
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
      role: role ?? this.role,
      userId: userId ?? this.userId,
    );
  }

  bool get isPatient => role == 'Patient';
  bool get isCaregiver => role != 'Patient';
}

class AuthCubit extends Cubit<AuthState> {
  final DatabaseReference _db = FirebaseDatabase.instance.ref();

  AuthCubit() : super(const AuthState());

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    emit(state.copyWith(status: AuthStatus.loading));
    await Future.delayed(const Duration(milliseconds: 800));

    // Generate simple userId from email
    final userId = email.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');

    // Load role from Firebase
    try {
      final snapshot = await _db.child('users/$userId/role').get();
      final role = snapshot.exists ? snapshot.value.toString() : 'Caregiver';

      emit(state.copyWith(
        status: AuthStatus.authenticated,
        role: role,
        userId: userId,
      ));
    } catch (e) {
      emit(state.copyWith(
        status: AuthStatus.authenticated,
        role: 'Caregiver',
        userId: userId,
      ));
    }
  }

  Future<void> signUp({
    required String email,
    required String password,
    required String role,
  }) async {
    emit(state.copyWith(status: AuthStatus.loading));
    await Future.delayed(const Duration(milliseconds: 800));

    final userId = email.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');

    // Save user role to Firebase
    try {
      await _db.child('users/$userId').set({
        'email': email,
        'role': role,
        'createdAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      print('Error saving user: $e');
    }

    emit(state.copyWith(
      status: AuthStatus.authenticated,
      role: role,
      userId: userId,
    ));
  }

  void signOut() {
    emit(state.copyWith(status: AuthStatus.unauthenticated));
  }

  void skipAuth() {
    emit(state.copyWith(
      status: AuthStatus.authenticated,
      role: 'Caregiver',
    ));
  }
}