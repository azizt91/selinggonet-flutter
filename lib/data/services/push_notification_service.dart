import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Push notification Firebase (FCM) untuk admin: pelanggan down/up
/// dari Netwatch MikroTik. Token perangkat admin disimpan ke tabel
/// device_tokens di Supabase; Edge Function netwatch-sync yang
/// mengirim notifnya saat status berubah.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

class PushNotificationService {
  static final _local = FlutterLocalNotificationsPlugin();

  static Future<void> init() async {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _local.initialize(
      const InitializationSettings(android: androidInit),
    );

    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);

    // Notif saat aplikasi sedang dibuka: tampilkan sebagai notif lokal.
    FirebaseMessaging.onMessage.listen((message) {
      final n = message.notification;
      if (n == null) return;
      _local.show(
        n.hashCode,
        n.title,
        n.body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'netwatch',
            'Status Pelanggan',
            channelDescription: 'Pelanggan down/up dari Netwatch MikroTik',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    });

    await _saveToken(await messaging.getToken());
    messaging.onTokenRefresh.listen(_saveToken);

    // Kalau admin baru login sesudah aplikasi dibuka, simpan tokennya.
    Supabase.instance.client.auth.onAuthStateChange.listen((_) async {
      await _saveToken(await messaging.getToken());
    });
  }

  static Future<void> _saveToken(String? token) async {
    if (token == null || token.isEmpty) return;
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) return;
    try {
      // Hanya admin yang menerima notif down/up.
      final profile = await supabase
          .from('profiles')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      if (profile == null || profile['role'] != 'ADMIN') return;

      await supabase.from('device_tokens').upsert(
        {
          'user_id': user.id,
          'token': token,
          'platform': 'android',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'token',
      );
    } catch (e) {
      // Tabel belum dibuat / offline: jangan ganggu aplikasi.
      print('⚠️ [FCM] Gagal simpan token: $e');
    }
  }
}
