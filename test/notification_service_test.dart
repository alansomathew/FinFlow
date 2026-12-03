import 'package:finflow/src/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records notifications instead of showing them. Later alert logic
/// (daily budget, envelopes) is tested against this.
class FakeNotificationService implements NotificationService {
  final shown = <({int id, NotificationChannelKind channel, String title})>[];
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
    shown.add((id: id, channel: channel, title: title));
  }

  @override
  Future<void> cancel(int id) async => shown.removeWhere((n) => n.id == id);

  @override
  Future<void> schedule({
    required int id,
    required NotificationChannelKind channel,
    required String title,
    required String body,
    required DateTime at,
    NotificationTarget? target,
  }) async {}
}

void main() {
  group('NotificationTarget', () {
    test('a payload names the tab to open', () {
      expect(
        NotificationTarget.fromPayload('budget'),
        NotificationTarget.budget,
      );
      expect(NotificationTarget.fromPayload('budget')!.tabIndex, 2);
      expect(NotificationTarget.fromPayload('dashboard')!.tabIndex, 0);
    });

    test('a missing or unknown payload opens nothing in particular', () {
      expect(NotificationTarget.fromPayload(null), isNull);
      expect(NotificationTarget.fromPayload('settings'), isNull);
    });
  });

  test('each channel has its own Android id', () {
    final ids = NotificationChannelKind.values.map((c) => c.id).toSet();
    expect(ids, hasLength(NotificationChannelKind.values.length));
  });

  test('the fake records and cancels notifications', () async {
    final fake = FakeNotificationService();
    await fake.show(
      id: 1,
      channel: NotificationChannelKind.alerts,
      title: 'Over today\'s limit',
      body: 'New limit ₹464 a day',
      target: NotificationTarget.dashboard,
    );
    expect(fake.shown.single.channel, NotificationChannelKind.alerts);
    await fake.cancel(1);
    expect(fake.shown, isEmpty);
  });
}
