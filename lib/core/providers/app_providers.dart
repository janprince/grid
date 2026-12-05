import '../utils/device_location.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api/api_client.dart';
import '../data/api/live_repositories.dart';
import '../data/api/session_store.dart';
import '../data/app_prefs.dart';
import '../data/repositories.dart';
import '../models/models.dart';

/// Overridden in main() with the real instance.
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('Override in main()'),
);

final appPrefsProvider = Provider<AppPrefs>(
  (ref) => AppPrefs(ref.watch(sharedPrefsProvider)),
);

/// Overridden in main() with an instance whose session is already loaded, so
/// the first route can be decided synchronously.
final sessionStoreProvider = Provider<SessionStore>((ref) => SessionStore());

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(ref.watch(sessionStoreProvider)),
);

final authApiProvider = Provider<AuthApi>(
  (ref) => LiveAuthApi(
    ref.watch(apiClientProvider),
    ref.watch(sessionStoreProvider),
  ),
);

final propertiesApiProvider = Provider<PropertiesApi>(
  (ref) => LivePropertiesApi(ref.watch(apiClientProvider)),
);

final utilityAccountsApiProvider = Provider<UtilityAccountsApi>(
  (ref) => LiveUtilityAccountsApi(ref.watch(apiClientProvider)),
);

final billPaymentsApiProvider = Provider<BillPaymentsApi>(
  (ref) => LiveBillPaymentsApi(ref.watch(apiClientProvider)),
);

final servicesApiProvider = Provider<ServicesApi>(
  (ref) => LiveServicesApi(ref.watch(apiClientProvider)),
);

/// The neighbourhoods GRID serves, for the home form's area picker.
final serviceAreasProvider = FutureProvider<List<ServiceArea>>(
  retry: (retryCount, error) => null,
  (ref) => ref.watch(servicesApiProvider).areas(),
);

/// Where the phone is. A provider so tests can stand in for the GPS.
final deviceLocationProvider = Provider<DeviceLocation>(
  (ref) => const DeviceLocation(),
);

/// What can be booked. Failing loads surface at once so screens can offer a
/// retry rather than spinning.
final catalogueProvider = FutureProvider<ServiceCatalogue>(
  retry: (retryCount, error) => null,
  (ref) => ref.watch(servicesApiProvider).catalogue(),
);

// ---------------------------------------------------------------------------
// Session
// ---------------------------------------------------------------------------

/// [needsProfile]: signed in, but has not told GRID their name yet.
enum AuthStatus { needsOnboarding, loggedOut, needsProfile, loggedIn }

class SessionState {
  const SessionState({required this.status, this.user});

  final AuthStatus status;
  final AppUser? user;
}

class SessionNotifier extends Notifier<SessionState> {
  @override
  SessionState build() {
    // A refresh token the server rejects ends the session everywhere.
    ref.watch(apiClientProvider).onSessionExpired = () =>
        state = const SessionState(status: AuthStatus.loggedOut);
    if (!ref.watch(appPrefsProvider).onboardingDone) {
      return const SessionState(status: AuthStatus.needsOnboarding);
    }
    final user = ref.watch(authApiProvider).currentUser;
    if (user != null && user.profileComplete) {
      // Pick up profile changes made from another device.
      Future.microtask(_refreshUser);
    }
    return _stateFor(user);
  }

  static SessionState _stateFor(AppUser? user) => switch (user) {
    null => const SessionState(status: AuthStatus.loggedOut),
    AppUser(profileComplete: false) => SessionState(
      status: AuthStatus.needsProfile,
      user: user,
    ),
    _ => SessionState(status: AuthStatus.loggedIn, user: user),
  };

  Future<void> _refreshUser() async {
    try {
      final user = await ref.read(authApiProvider).refreshUser();
      if (state.user?.id == user.id) state = _stateFor(user);
    } on Object {
      // Offline or expired: keep the cached profile; expiry is handled by the client.
    }
  }

  Future<void> completeOnboarding() async {
    await ref.read(appPrefsProvider).setOnboardingDone();
    state = _stateFor(ref.read(authApiProvider).currentUser);
  }

  /// Verifies the code; the router then moves on to profile setup or home.
  Future<void> verifyOtp(String phoneNumber, String code) async {
    final user = await ref.read(authApiProvider).verifyOtp(phoneNumber, code);
    state = _stateFor(user);
  }

  Future<void> completeProfile({
    required String firstName,
    String? lastName,
    String? email,
  }) async {
    final user = await ref
        .read(authApiProvider)
        .updateProfile(firstName: firstName, lastName: lastName, email: email);
    state = _stateFor(user);
  }

  Future<void> signOut() async {
    await ref.read(authApiProvider).signOut();
    state = const SessionState(status: AuthStatus.loggedOut);
  }

  /// Deletes the account for good; on success the person is signed out.
  Future<void> deleteAccount() async {
    await ref.read(authApiProvider).deleteAccount();
    state = const SessionState(status: AuthStatus.loggedOut);
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(
  SessionNotifier.new,
);

/// The signed-in person's id, or null. Home data reloads when it changes.
final _signedInUserIdProvider = Provider<String?>((ref) {
  final session = ref.watch(sessionProvider);
  return session.status == AuthStatus.loggedIn ? session.user?.id : null;
});

// ---------------------------------------------------------------------------
// Properties
// ---------------------------------------------------------------------------

/// A server-owned list cached for the UI. Every change goes to the API and
/// is followed by a reload, because the server also moves defaults and
/// unlinks accounts as side effects.
abstract class _ServerListNotifier<T> extends Notifier<List<T>> {
  /// Bumped on every build so a reload for a previous user is discarded.
  int _generation = 0;

  Future<List<T>> fetch();

  @override
  List<T> build() {
    final generation = ++_generation;
    final userId = ref.watch(_signedInUserIdProvider);
    if (userId == null) return const [];
    Future.microtask(() => _reload(generation));
    return const [];
  }

  Future<void> refresh() => _reload(_generation);

  Future<void> _reload(int generation) async {
    try {
      final items = await fetch();
      if (generation == _generation && ref.mounted) {
        state = items;
        onLoaded();
      }
    } on Object catch (error) {
      debugPrint('Could not load ${T.toString()} list: $error');
      if (generation == _generation && ref.mounted) onLoaded();
    }
  }

  void onLoaded() {}
}

class PropertiesNotifier extends _ServerListNotifier<Property> {
  PropertiesApi get _api => ref.read(propertiesApiProvider);

  @override
  Future<List<Property>> fetch() => _api.list();

  @override
  void onLoaded() => ref.read(homesLoadedProvider.notifier).markLoaded();

  /// Saves a new home; returns it as stored.
  Future<Property> add(Property draft, {bool makePrimary = false}) async {
    final created = await _api.create(draft);
    if (makePrimary && !created.isPrimary) await _api.makePrimary(created.id);
    await refresh();
    return created;
  }

  Future<void> save(Property property, {bool makePrimary = false}) async {
    await _api.update(property);
    if (makePrimary && !property.isPrimary) {
      await _api.makePrimary(property.id);
    }
    await refresh();
  }

  Future<void> remove(String id) async {
    await _api.archive(id);
    if (ref.read(selectedPropertyIdProvider) == id) {
      ref.read(selectedPropertyIdProvider.notifier).select(null);
    }
    await refresh();
    // Accounts linked to it were unlinked by the archive.
    await ref.read(accountsProvider.notifier).refresh();
  }

  Future<void> setPrimary(String id) async {
    await _api.makePrimary(id);
    await refresh();
  }
}

final propertiesProvider = NotifierProvider<PropertiesNotifier, List<Property>>(
  PropertiesNotifier.new,
);

/// False until the signed-in person's homes have been fetched once, so the
/// dashboard can tell "loading" apart from "no homes yet".
class HomesLoadedNotifier extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(_signedInUserIdProvider);
    return false;
  }

  void markLoaded() => state = true;
}

final homesLoadedProvider = NotifierProvider<HomesLoadedNotifier, bool>(
  HomesLoadedNotifier.new,
);

/// The home the person picked in the switcher; null means "the primary one".
class SelectedPropertyIdNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(_signedInUserIdProvider);
    return null;
  }

  void select(String? id) => state = id;
}

final selectedPropertyIdProvider =
    NotifierProvider<SelectedPropertyIdNotifier, String?>(
      SelectedPropertyIdNotifier.new,
    );

final selectedPropertyProvider = Provider<Property?>((ref) {
  final id = ref.watch(selectedPropertyIdProvider);
  final properties = ref.watch(propertiesProvider);
  if (properties.isEmpty) return null;
  for (final p in properties) {
    if (p.id == id) return p;
  }
  return properties.firstWhere(
    (p) => p.isPrimary,
    orElse: () => properties.first,
  );
});

final propertyByIdProvider = Provider.family<Property?, String?>((ref, id) {
  if (id == null) return null;
  final properties = ref.watch(propertiesProvider);
  for (final p in properties) {
    if (p.id == id) return p;
  }
  return null;
});

// ---------------------------------------------------------------------------
// Utility accounts
// ---------------------------------------------------------------------------

class AccountsNotifier extends _ServerListNotifier<UtilityAccount> {
  UtilityAccountsApi get _api => ref.read(utilityAccountsApiProvider);

  @override
  Future<List<UtilityAccount>> fetch() => _api.list();

  Future<UtilityAccount> add(UtilityAccount draft) async {
    final created = await _api.create(draft);
    await refresh();
    return created;
  }

  Future<void> save(UtilityAccount account) async {
    await _api.update(account);
    await refresh();
  }

  Future<void> remove(String id) async {
    await _api.archive(id);
    await refresh();
  }
}

final accountsProvider =
    NotifierProvider<AccountsNotifier, List<UtilityAccount>>(
      AccountsNotifier.new,
    );

final accountsByTypeProvider =
    Provider.family<List<UtilityAccount>, UtilityType>((ref, type) {
      final accounts = ref.watch(accountsProvider);
      final filtered = accounts.where((a) => a.type == type).toList()
        ..sort((a, b) {
          if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
          return a.nickname.compareTo(b.nickname);
        });
      return filtered;
    });

// ---------------------------------------------------------------------------
// Transactions
// ---------------------------------------------------------------------------

/// Bill payment history, read from the orders API.
///
/// A payment can take minutes to settle, and people leave the waiting screen
/// before it does, so while a recent one is unfinished the list keeps
/// reloading itself.
class TransactionsNotifier extends _ServerListNotifier<PaymentTransaction> {
  static const _followEvery = Duration(seconds: 15);
  static const _followFor = Duration(minutes: 30);

  Timer? _followUp;

  @override
  List<PaymentTransaction> build() {
    ref.onDispose(() => _followUp?.cancel());
    return super.build();
  }

  @override
  Future<List<PaymentTransaction>> fetch() async {
    final orders = await ref.read(billPaymentsApiProvider).history();
    return [for (final order in orders) _describe(order)];
  }

  @override
  void onLoaded() {
    _followUp?.cancel();
    final now = DateTime.now();
    final settling = state.any(
      (t) =>
          t.status == TransactionStatus.pending &&
          now.difference(t.createdAt) < _followFor,
    );
    if (settling) _followUp = Timer(_followEvery, refresh);
  }

  /// The order as a transaction, named the way the person saved it.
  PaymentTransaction _describe(BillOrder order) {
    final saved = ref
        .read(accountsProvider)
        .where((a) => a.id == order.savedAccountId)
        .firstOrNull;
    return order.toTransaction(
      nickname: saved?.nickname,
      propertyLabel: ref.read(propertyByIdProvider(order.propertyId))?.nickname,
    );
  }
}

final transactionsProvider =
    NotifierProvider<TransactionsNotifier, List<PaymentTransaction>>(
      TransactionsNotifier.new,
    );

// ---------------------------------------------------------------------------
// Service requests
// ---------------------------------------------------------------------------

/// The signed-in person's bookings, kept in step with GRID. Screens replace a
/// booking here whenever an action returns its new state.
class ServiceRequestsNotifier extends _ServerListNotifier<ServiceRequest> {
  @override
  Future<List<ServiceRequest>> fetch() =>
      ref.read(servicesApiProvider).requests();

  /// Puts the newest copy of a booking in the list, first if it is new.
  void put(ServiceRequest request) {
    final index = state.indexWhere((r) => r.id == request.id);
    state = index < 0
        ? [request, ...state]
        : [
            for (final r in state)
              if (r.id == request.id) request else r,
          ];
  }
}

final serviceRequestsProvider =
    NotifierProvider<ServiceRequestsNotifier, List<ServiceRequest>>(
      ServiceRequestsNotifier.new,
    );

final serviceRequestByIdProvider = Provider.family<ServiceRequest?, String>((
  ref,
  id,
) {
  for (final r in ref.watch(serviceRequestsProvider)) {
    if (r.id == id) return r;
  }
  return null;
});

// ---------------------------------------------------------------------------
// Reminders & activity
// ---------------------------------------------------------------------------

final remindersProvider = Provider<List<Reminder>>((ref) => const []);

final activityProvider = Provider<List<ActivityItem>>((ref) {
  final txs = ref.watch(transactionsProvider);
  final requests = ref.watch(serviceRequestsProvider);
  final items = [
    ...txs.map(ActivityItem.fromTransaction),
    ...requests.map(ActivityItem.fromRequest),
  ]..sort((a, b) => b.date.compareTo(a.date));
  return items;
});

/// GRID charges the mobile money wallet on the signed-in number; there are no
/// other methods to save yet.
final paymentMethodsProvider = Provider<List<PaymentMethod>>((ref) {
  final phone = ref.watch(sessionProvider).user?.phone;
  if (phone == null) return const [];
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  return [
    PaymentMethod(
      id: 'momo',
      kind: PaymentMethodKind.momo,
      label: MobileNetwork.guess(phone)?.walletLabel ?? 'Mobile Money',
      maskedNumber:
          '•••• ${digits.substring(digits.length < 4 ? 0 : digits.length - 4)}',
      isDefault: true,
    ),
  ];
});
