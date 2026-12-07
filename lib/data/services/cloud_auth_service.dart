import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Optional Firebase Authentication service. Gracefully degrades to signed-out
/// offline mode when Firebase is not initialized (e.g., in unit/widget tests).
class CloudAuthService {
  bool get isAvailable => Firebase.apps.isNotEmpty;

  User? get currentUser => isAvailable ? FirebaseAuth.instance.currentUser : null;

  Stream<User?> authStateChanges() {
    if (!isAvailable) return Stream<User?>.value(null);
    return FirebaseAuth.instance.authStateChanges();
  }

  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) async {
    return FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<UserCredential> registerWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    if (displayName != null && displayName.trim().isNotEmpty) {
      await cred.user?.updateDisplayName(displayName.trim());
    }
    return cred;
  }

  Future<void> sendPasswordReset(String email) async {
    await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> signOut() async {
    if (!isAvailable) return;
    await FirebaseAuth.instance.signOut();
  }

  Future<void> reauthenticateWithPassword(String password) async {
    final user = currentUser;
    final email = user?.email;
    if (user == null || email == null || email.isEmpty) {
      throw FirebaseAuthException(
        code: 'user-mismatch',
        message: 'No signed-in email account found.',
      );
    }
    final cred = EmailAuthProvider.credential(
      email: email,
      password: password,
    );
    await user.reauthenticateWithCredential(cred);
  }

  Future<void> deleteCurrentUser() async {
    final user = currentUser;
    if (user == null) return;
    await user.delete();
  }
}

