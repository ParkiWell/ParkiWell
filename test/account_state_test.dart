import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/state/account_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What a launch without a connection knows about the account.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AccountState> launch() async {
    final account = AccountState(
      cloud: CloudBackendService(),
      prefs: SharedPreferences.getInstance(),
    );
    await account.load();
    return account;
  }

  test('an account that is gone stays gone until the server says '
      'otherwise', () async {
    SharedPreferences.setMockInitialValues({
      AccountState.signInMarkKey: 'mark',
      'parkiwell_account_mode_v1': AccountState.memberMode,
      'userID': 'ada',
    });
    final account = await launch();
    await account.noteProfileRow('ben', exists: false);
    expect(account.isAccountGone, isFalse);
    await account.noteProfileRow('ada', exists: false);
    expect(account.isAccountGone, isTrue);
    expect(account.mayContinueAsGuest, isTrue);

    final later = await launch();
    expect(later.isAccountGone, isTrue);
    await later.noteProfileRow('ada', exists: true);
    expect((await launch()).isAccountGone, isFalse);
  });

  test('a deletion that an earlier version noted counts', () async {
    SharedPreferences.setMockInitialValues({
      'parkiwell_account_mode_v1': AccountState.memberMode,
      'userID': 'ada',
      AccountState.deletionKey: ['ada', 'keep', 'asked'],
    });
    final deletion = (await launch()).deletion!;
    expect(deletion.uid, 'ada');
    expect(deletion.keepsRecords, isTrue);
    expect(deletion.isConfirmed, isFalse);
    // Its request is over, so the next answer about the account settles it.
    expect(
      DateTime.now().difference(deletion.askedAt),
      greaterThan(const Duration(days: 1)),
    );
  });
}
