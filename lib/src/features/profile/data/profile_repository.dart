import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../sync/cloud_writer.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/personal_profile.dart';

/// Stores the [PersonalProfile] on the phone (per user) and, for a
/// signed-in user, in Firestore at `users/{uid}/profile/me`, so a new phone
/// doesn't ask again.
class ProfileRepository {
  ProfileRepository(this._ref, this.uid);

  final Ref _ref;
  final String uid;

  String get _key => 'personal_profile_$uid';

  /// The uid AuthNotifier gives every guest.
  static const guestUid = 'guest_user_id';

  Future<PersonalProfile?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final local = prefs.getString(_key);
    if (local != null) {
      return PersonalProfile.fromMap(jsonDecode(local) as Map<String, dynamic>);
    }
    // A signed-in user on a new phone: their saved profile, fetched once.
    final cloud = await _fetchCloud(prefs);
    if (cloud != null) return cloud;
    // A guest who just signed in (Upgrade to Cloud Sync): keep the
    // profile they already filled in, and back it up.
    final guest = prefs.getString('personal_profile_$guestUid');
    if (uid != guestUid && guest != null) {
      final profile = PersonalProfile.fromMap(
        jsonDecode(guest) as Map<String, dynamic>,
      );
      await save(profile);
      return profile;
    }
    return null;
  }

  Future<PersonalProfile?> _fetchCloud(SharedPreferences prefs) async {
    if (_ref.read(cloudWriterProvider) == null) return null;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('profile')
          .doc('me')
          .get()
          .timeout(const Duration(seconds: 6));
      final data = doc.data();
      if (data == null) return null;
      final profile = PersonalProfile.fromMap(data);
      await prefs.setString(_key, jsonEncode(profile.toMap()));
      return profile;
    } catch (e) {
      debugPrint('Profile fetch failed: $e');
      return null;
    }
  }

  Future<void> save(PersonalProfile profile) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(profile.toMap()));
    _ref.read(cloudWriterProvider)?.set('profile', 'me', profile.toMap());
  }
}

class ProfileNotifier extends StateNotifier<AsyncValue<PersonalProfile?>> {
  ProfileNotifier(this._repo) : super(const AsyncValue.loading()) {
    _load();
  }

  final ProfileRepository? _repo;

  Future<void> _load() async {
    final repo = _repo;
    if (repo == null) {
      state = const AsyncValue.data(null);
      return;
    }
    try {
      state = AsyncValue.data(await repo.load());
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> save(PersonalProfile profile) async {
    await _repo?.save(profile);
    state = AsyncValue.data(profile);
  }
}

/// The signed-in (or guest) user's profile; null data when none is saved
/// yet. Reloads when the user changes.
final personalProfileProvider =
    StateNotifierProvider<ProfileNotifier, AsyncValue<PersonalProfile?>>((ref) {
      final user = ref.watch(authProvider);
      return ProfileNotifier(
        user == null ? null : ProfileRepository(ref, user.uid),
      );
    });

/// The name to show for the user anywhere in the app: the one entered in
/// their profile (guests included), else the sign-in name.
final displayNameProvider = Provider<String>((ref) {
  final entered = ref.watch(personalProfileProvider).valueOrNull?.name.trim();
  if (entered != null && entered.isNotEmpty) return entered;
  final user = ref.watch(authProvider);
  if (user == null || user.isGuest) return 'Guest';
  return user.displayName;
});

/// First letter of [displayNameProvider], for avatars.
String initialOf(String name) =>
    name.trim().isEmpty ? 'U' : name.trim().characters.first.toUpperCase();
