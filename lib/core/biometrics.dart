import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// Biometric authentication helper for Pocket using local_auth.
class BiometricService {
  BiometricService._({LocalAuthentication? auth}) : _auth = auth ?? LocalAuthentication();
  static final BiometricService instance = BiometricService._();

  final LocalAuthentication _auth;
  bool _isAuthenticating = false;

  /// Whether an authentication prompt is currently active.
  bool get isAuthenticating => _isAuthenticating;

  /// Checks if the device has biometric hardware or screen lock security configured.
  Future<bool> isAvailable() async {
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final isSupported = await _auth.isDeviceSupported();
      return canCheck || isSupported;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Prompts the user with biometric (fingerprint/face) or device credentials (PIN/pattern).
  Future<bool> authenticate({String reason = 'Unlock Pocket to access your ledger'}) async {
    if (_isAuthenticating) {
      // Avoid concurrent calls to authenticate() which throw auth_in_progress
      return false;
    }

    try {
      final available = await isAvailable();
      if (!available) {
        // Allow pass-through if device has no hardware sensor or credentials setup
        return true;
      }

      _isAuthenticating = true;
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        sensitiveTransaction: false, // Ensures system notifications/focus changes don't abort prompt
        persistAcrossBackgrounding: true,
      );
    } on PlatformException catch (e) {
      if (e.code == 'auth_in_progress') {
        return false;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      _isAuthenticating = false;
    }
  }

  /// Cancels any active authentication prompt.
  Future<void> cancelAuthentication() async {
    try {
      await _auth.stopAuthentication();
    } catch (_) {}
    _isAuthenticating = false;
  }
}
