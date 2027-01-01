import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the next person finds in the settings store after someone signs out.
///
/// Every key that the app stores is in one of the two lists. A key belongs in
/// [staying] only if it says nothing about the person who used the device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const owner = 'person-1';
  const staying = <String, Object>{
    'theme': true,
    'parkiwell_feature_flags_v1': '{"motion_coach":true}',
    'parkiwell_main_tutorial_completed_v1': true,
    'parkiwell_motion_coach_practice_v1': true,
    'parkiwell_motion_coach_speech_enabled_v1': true,
    'parkiwell_motion_coach_haptics_enabled_v1': true,
    'parkiwell_motion_coach_introduced_v1': true,
    // The results of this account still have to be deleted on the server. That
    // happens when the same account signs in again.
    'parkiwell_motion_bulk_delete_pending_v2:$owner': true,
    'parkiwell_motion_bulk_delete_through_v1:$owner':
        '2026-12-30T10:00:00.000Z',
  };
  const leaving = <String, Object>{
    'userID': owner,
    'community_alias': 'Member-100001',
    'community_use_real_name': true,
    'community_blocked_users_v1': ['person-2'],
    'community_pending_block_ops_v1': ['block|person-2'],
    'community_post_times_v1': ['2026-12-30T10:00:00.000'],
    'medication_reminders_enabled_v1': true,
    'medication_reminder_hour_v1': 8,
    'medication_reminder_minute_v1': 30,
    'medication_reminder_hide_names_v1': true,
    'parkiwell_account_deletion_v1': [owner, 'keep', 'asked'],
    'parkiwell_account_gone_v1': owner,
    'parkiwell_account_loaded_v1': [owner, '2026-12-30T10:00:00.000'],
    'parkiwell_account_mode_v1': 'account',
    'parkiwell_care_focus_v1': ['movement'],
    'parkiwell_care_focus_first_v1': 'movement',
    'parkiwell_care_focus_ask_again_v1': true,
    'parkiwell_community_cache_v1': 'sealed',
    'parkiwell_custom_symptoms_v1': ['Drooling'],
    'parkiwell_custom_symptoms_removed_v1': ['Drooling'],
    'parkiwell_custom_symptoms_v2': 'sealed',
    'parkiwell_deleted_while_unopened_v1': ['log:1'],
    'parkiwell_last_sync_status_v1': 'Synced',
    'parkiwell_last_sync_time_v1': '2026-12-30T10:00:00.000',
    'parkiwell_left_account_v1': owner,
    'parkiwell_left_behind_v1': 'records',
    'parkiwell_legal_acceptance_v1': '{"terms":{}}',
    'parkiwell_local_cache_v1': 'sealed',
    'parkiwell_motion_bulk_delete_pending_v1': true,
    'parkiwell_motion_coach_ai_summary_v1': true,
    // The next person did not choose that an exercise starts by itself.
    'parkiwell_motion_coach_auto_start_v1': true,
    'parkiwell_motion_coach_auto_start_offered_v1': true,
    'parkiwell_motion_coach_sync_enabled_v1': true,
    'parkiwell_motion_kept_here_v1': ['result-1'],
    'parkiwell_motion_session_history_v1': 'sealed',
    'parkiwell_pending_mutations_v1': 'sealed',
    'parkiwell_restore_undo_v1': ['parkiwell_local_cache_v1'],
    'parkiwell_restore_undo_v1:parkiwell_local_cache_v1': 'sealed',
    'parkiwell_sign_in_mark_v1': 'mark',
    'parkiwell_symptom_draft_v1': 'sealed',
    'parkiwell_unopened_caches_v1': ['sealed'],
    'parkiwell_unopened_journals_v1': ['sealed'],
    'parkiwell_unopened_symptoms_v1': ['sealed'],
  };

  /// The keys of the keychain, which these lists do not cover.
  const inKeychain = {
    'parkiwell_cache_data_key_v1',
    'parkiwell_cache_data_key_removed_v1',
    'parkiwell_supabase_session_v1',
  };

  test('every key in the code is in one of the lists', () {
    final names = {
      for (final key in [...staying.keys, ...leaving.keys])
        key.split(':').first,
    };
    final versioned = RegExp(
      r"'((?:parkiwell|community|medication)_[a-z0-9_]+_v\d+)",
    );
    final written = RegExp(
      r"\.set(?:Bool|Int|Double|String|StringList)\(\s*'([^'$]+)",
    );
    final found = <String>{
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final pattern in [versioned, written])
            for (final match in pattern.allMatches(file.readAsStringSync()))
              match[1]!,
    }..removeAll(inKeychain);

    expect(found, isNotEmpty);
    expect(
      found.difference(names),
      isEmpty,
      reason:
          'Add the key to a list, and remove it in signOut() if it says '
          'something about the person.',
    );
  });

  test('signing out leaves only settings of the device', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final singleton = Singleton();
    await singleton.initialize();
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    await singleton.saveLog('09:00, 1 July 2026', 'Tremor', 'Mild');

    final prefs = await SharedPreferences.getInstance();
    for (final MapEntry(:key, :value) in {...staying, ...leaving}.entries) {
      await switch (value) {
        final bool value => prefs.setBool(key, value),
        final int value => prefs.setInt(key, value),
        final List<String> value => prefs.setStringList(key, value),
        _ => prefs.setString(key, '$value'),
      };
    }
    await singleton.signOut();
    // A late write would bring something of the last person back.
    await Future<void>.delayed(const Duration(milliseconds: 100));

    // This one stores that there is no answer.
    expect(prefs.getString('parkiwell_legal_acceptance_v1'), '{}');
    expect(
      prefs.getKeys().difference({'parkiwell_legal_acceptance_v1'}),
      staying.keys.toSet(),
    );
  });
}
