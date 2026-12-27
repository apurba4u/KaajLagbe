import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/env_config.dart';

/// Optional Firebase Cloud Messaging (FCM) service.
/// Strictly guarded by [EnvConfig.fcmEnabled] and try/catch so that
/// missing Firebase configuration never crashes the app or blocks
/// in-app Supabase notifications.
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  bool _initialized = false;
  String? _registeredUserId;

  bool get isInitialized => _initialized;

  /// Safely initializes Firebase if [EnvConfig.fcmEnabled] is true.
  /// Never throws if Firebase config files are missing.
  Future<bool> initializeSafely() async {
    if (!EnvConfig.fcmEnabled) {
      return false;
    }
    if (_initialized) return true;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      await FirebaseMessaging.instance.requestPermission();
      _initialized = true;
      return true;
    } catch (e) {
      debugPrint('[NotificationService] FCM disabled/unconfigured: $e');
      _initialized = false;
      return false;
    }
  }

  /// Registers the current device's FCM token in `public.device_tokens`.
  /// Safely no-ops when FCM is disabled or unconfigured.
  Future<void> registerTokenForUser({
    required SupabaseClient supabase,
    required String userId,
  }) async {
    if (!EnvConfig.fcmEnabled) return;
    if (_registeredUserId == userId) return;

    final ready = await initializeSafely();
    if (!ready) return;

    try {
      _registeredUserId = userId;
      FirebaseMessaging.instance.onRegistered.listen((newToken) async {
        if (newToken.isEmpty) return;
        try {
          await supabase.from('device_tokens').upsert(
            {
              'user_id': userId,
              'token': newToken,
              'platform': _currentPlatform(),
            },
            onConflict: 'user_id,token',
          );
        } catch (_) {}
      });
      await FirebaseMessaging.instance.register();
    } catch (e) {
      debugPrint('[NotificationService] Token registration skipped: $e');
    }
  }

  String _currentPlatform() {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'other';
    }
  }
}
