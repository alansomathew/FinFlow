import 'package:finflow/src/services/notification_service.dart';

/// Records notifications instead of showing them.
class FakeNotificationService implements NotificationService {
  final shown =
      <
        ({
          int id,
          NotificationChannelKind channel,
          String title,
          String body,
          NotificationTarget? target,
        })
      >[];
  bool permitted = true;

  @override
  Future<NotificationTarget?> init() async => null;

  @override
  Future<bool> isPermitted() async => permitted;

  @override
  Future<bool> requestPermission() async => permitted = true;

  @override
  Future<void> show({
    required int id,
    required NotificationChannelKind channel,
    required String title,
    required String body,
    NotificationTarget? target,
  }) async {
    shown.add((
      id: id,
      channel: channel,
      title: title,
      body: body,
      target: target,
    ));
  }

  @override
  Future<void> cancel(int id) async => shown.removeWhere((n) => n.id == id);
}
