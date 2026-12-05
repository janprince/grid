import 'dart:math';

import 'package:grid/core/data/api/api_exception.dart';
import 'package:grid/core/data/app_prefs.dart';
import 'package:grid/core/data/repositories.dart';
import 'package:grid/core/models/models.dart';
import 'package:grid/core/utils/device_location.dart';

/// In-memory stand-ins for the GRID API, for widget tests only. The app itself
/// always talks to the live API.

const AppUser _user = AppUser(
  id: 'u1',
  name: 'Test Person',
  phone: '+233551234567',
);

const List<Property> _seedProperties = [
  Property(
    id: 'p1',
    nickname: 'My Home',
    area: 'East Legon',
    city: 'Accra',
    address: '45 Test Avenue, East Legon',
    kind: PropertyKind.house,
    isPrimary: true,
  ),
];

final List<UtilityAccount> _seedAccounts = [
  const UtilityAccount(
    id: 'a1',
    type: UtilityType.ecg,
    accountNumber: '14258901334',
    nickname: 'My Home Meter',
    propertyId: 'p1',
    isDefault: true,
  ),
];

final Random _rng = Random();

String _ref(String prefix) => '$prefix-${1000 + _rng.nextInt(9000)}';

class FakeAuthApi implements AuthApi {
  FakeAuthApi(this._prefs, {this.deletionBlockedBy = const []});

  final AppPrefs _prefs;

  /// Reasons the server gives for refusing to delete the account yet.
  final List<String> deletionBlockedBy;

  /// The test OTP, echoed back as [OtpChallenge.developmentCode].
  static const String demoCode = '123456';

  @override
  AppUser? get currentUser => _prefs.loggedIn
      ? AppUser(
          id: _user.id,
          name: _prefs.userName ?? _user.name,
          phone: _prefs.userPhone ?? _user.phone,
          email: _prefs.userEmail,
        )
      : null;

  @override
  Future<OtpChallenge> requestOtp(String phoneNumber) async {
    await Future<void>.delayed(const Duration(milliseconds: 900));
    return OtpChallenge(
      phoneNumber: phoneNumber,
      resendAfterSeconds: 30,
      developmentCode: demoCode,
    );
  }

  @override
  Future<AppUser> verifyOtp(String phoneNumber, String code) async {
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (code != demoCode) {
      throw ApiException(
        code: 'auth.otp_invalid',
        message: 'That code is not correct.',
        statusCode: 400,
      );
    }
    _pendingPhone = phoneNumber;
    // Test sign-ins always walk through profile setup.
    return AppUser(
      id: _user.id,
      name: '',
      phone: phoneNumber,
      profileComplete: false,
    );
  }

  @override
  Future<AppUser> refreshUser() async => currentUser!;

  @override
  Future<AppUser> updateProfile({
    required String firstName,
    String? lastName,
    String? email,
  }) async {
    final name = [firstName, ?lastName].join(' ');
    await _prefs.saveSession(
      name: name,
      phone: _pendingPhone ?? _user.phone,
      email: email,
    );
    return currentUser!;
  }

  String? _pendingPhone;

  @override
  Future<void> signOut() => _prefs.clearSession();

  @override
  Future<void> deleteAccount() async {
    if (deletionBlockedBy.isNotEmpty) {
      throw ApiException(
        code: 'account.deletion_blocked',
        message: deletionBlockedBy.first,
        statusCode: 409,
        detail: {'reasons': deletionBlockedBy},
      );
    }
    await _prefs.clearSession();
  }
}

/// In-memory homes and saved accounts that follow the server's rules
/// (first home is primary, archiving a home unlinks its accounts, one
/// default per utility), like the live API.
class FakeHomeStore implements PropertiesApi {
  final List<Property> _properties = List.of(_seedProperties);
  final List<UtilityAccount> _accounts = List.of(_seedAccounts);

  String _newId(String prefix) =>
      '$prefix${DateTime.now().microsecondsSinceEpoch}';

  // Homes ------------------------------------------------------------------

  @override
  Future<List<Property>> list() async => List.of(_properties);

  @override
  Future<Property> create(Property draft) async {
    final property = Property(
      id: _newId('p'),
      nickname: draft.nickname,
      area: draft.area,
      city: draft.city,
      address: draft.address,
      kind: draft.kind,
      isPrimary: _properties.isEmpty,
      ghanaPostGps: draft.ghanaPostGps,
    );
    _properties.add(property);
    return property;
  }

  @override
  Future<Property> update(Property property) async {
    final index = _properties.indexWhere((p) => p.id == property.id);
    final saved = property.copyWith(isPrimary: _properties[index].isPrimary);
    _properties[index] = saved;
    return saved;
  }

  @override
  Future<void> archive(String id) async {
    final wasPrimary = _properties.any((p) => p.id == id && p.isPrimary);
    _properties.removeWhere((p) => p.id == id);
    for (var i = 0; i < _accounts.length; i++) {
      if (_accounts[i].propertyId == id) {
        _accounts[i] = _accounts[i].copyWith(clearProperty: true);
      }
    }
    if (wasPrimary && _properties.isNotEmpty) {
      await makePrimary(_properties.last.id);
    }
  }

  @override
  Future<void> makePrimary(String id) async {
    for (var i = 0; i < _properties.length; i++) {
      _properties[i] = _properties[i].copyWith(
        isPrimary: _properties[i].id == id,
      );
    }
  }

  // Saved accounts ---------------------------------------------------------

  Future<List<UtilityAccount>> listAccounts() async => List.of(_accounts);

  Future<UtilityAccount> createAccount(UtilityAccount draft) async {
    final hasDefault = _accounts.any(
      (a) => a.type == draft.type && a.isDefault,
    );
    final account = UtilityAccount(
      id: _newId('a'),
      type: draft.type,
      accountNumber: draft.accountNumber,
      nickname: draft.nickname,
      propertyId: draft.propertyId,
      isDefault: draft.isDefault || !hasDefault,
      lastPaidAt: draft.lastPaidAt,
      lastAmount: draft.lastAmount,
    );
    _accounts.add(account);
    if (account.isDefault) _singleDefault(account);
    return account;
  }

  Future<UtilityAccount> updateAccount(UtilityAccount account) async {
    final index = _accounts.indexWhere((a) => a.id == account.id);
    _accounts[index] = account;
    if (account.isDefault) _singleDefault(account);
    return account;
  }

  Future<void> archiveAccount(String id) async {
    final index = _accounts.indexWhere((a) => a.id == id);
    if (index < 0) return;
    final removed = _accounts.removeAt(index);
    if (removed.isDefault) {
      final sameType = _accounts.where((a) => a.type == removed.type);
      if (sameType.isNotEmpty) {
        _singleDefault(sameType.last.copyWith(isDefault: true));
      }
    }
  }

  void _singleDefault(UtilityAccount account) {
    for (var i = 0; i < _accounts.length; i++) {
      final a = _accounts[i];
      if (a.type == account.type) {
        _accounts[i] = a.id == account.id
            ? account
            : a.copyWith(isDefault: false);
      }
    }
  }
}

/// [FakeHomeStore]'s saved-account half, under the [UtilityAccountsApi]
/// method names (the store already uses `list`/`create` for homes).
class FakeUtilityAccountsApi implements UtilityAccountsApi {
  FakeUtilityAccountsApi(this._store);

  final FakeHomeStore _store;

  @override
  Future<List<UtilityAccount>> list() => _store.listAccounts();

  @override
  Future<UtilityAccount> create(UtilityAccount draft) =>
      _store.createAccount(draft);

  @override
  Future<UtilityAccount> update(UtilityAccount account) =>
      _store.updateAccount(account);

  @override
  Future<void> archive(String id) => _store.archiveAccount(id);
}

/// Demo bill payments: every lookup succeeds, and an order is approved and
/// delivered the first time it is read back after being placed.
class FakeBillPaymentsApi implements BillPaymentsApi {
  final Map<String, BillOrder> _orders = {};

  /// An order the server knows about but the app hasn't placed in this test.
  void addFromServer(BillOrder order) => _orders[order.id] = order;
  final Map<String, String> _byKey = {};

  @override
  Future<BillLookup> lookup(BillTarget target) async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    final type = utilityTypeForProduct(target.productCode);
    return BillLookup(
      productCode: target.productCode,
      accountNumber:
          target.meterNumber ??
          target.accountNumber ??
          target.phoneNumber ??
          '',
      // Airtime and data: the network knows one test number's owner.
      customerName: type.isPhoneAccount
          ? (target.accountNumber == '0244000111' ? 'AMA MENSAH' : '')
          : 'Test Customer',
      nameConfirmed:
          !type.isPhoneAccount || target.accountNumber == '0244000111',
      bundles: [
        if (type == UtilityType.dataBundle) ...const [
          BillBundle(value: 'bundle-1', label: '1 GB', amount: 10),
          BillBundle(
            value: 'DATANVSTRDLY',
            label: 'No Expiry - 22.29MB (GHs 0.5) · DATANVSTRDLY',
            amount: 0.5,
          ),
          BillBundle(value: 'b2', label: 'No expiry · 406.89MB', amount: 3),
          BillBundle(value: 'b3', label: 'No expiry · 2.78GB', amount: 40),
          BillBundle(value: 'b4', label: 'Daily · 120MB', amount: 1.5),
          BillBundle(value: 'b5', label: 'Weekly · 1.5GB', amount: 15),
          BillBundle(value: 'b6', label: 'Monthly · 6GB', amount: 50),
          BillBundle(value: 'b7', label: 'Night · 460MB', amount: 1.2),
        ],
      ],
      fixedPrice: type.isPlanBased,
      minAmount: type.isPlanBased ? null : 1,
      maxAmount: type.isPlanBased
          ? null
          : (type == UtilityType.airtime ? 100 : 1000),
    );
  }

  @override
  Future<BillOrder> placeOrder({
    required BillTarget target,
    required double amount,
    required String idempotencyKey,
    String? bundle,
    String? channel,
    String? savedAccountId,
    String? propertyId,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final existing = _byKey[idempotencyKey];
    if (existing != null) return _orders[existing]!;
    final now = DateTime.now();
    final id = 'bo${now.microsecondsSinceEpoch}';
    final order = BillOrder(
      id: id,
      reference: _ref('GRID'),
      productCode: target.productCode,
      accountNumber:
          target.meterNumber ??
          target.accountNumber ??
          target.phoneNumber ??
          '',
      customerName: 'Test Customer',
      principal: amount,
      fee: 0,
      total: amount,
      status: BillOrderStatus.awaitingPayment,
      createdAt: now,
      channel: channel ?? MobileNetwork.mtn.channel,
      awaitingApproval: true,
      maskedPhone: '23355****567',
      savedAccountId: savedAccountId,
      propertyId: propertyId,
    );
    _orders[id] = order;
    _byKey[idempotencyKey] = id;
    return order;
  }

  @override
  Future<BillOrder> order(String id) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final order = _orders[id]!;
    if (order.status != BillOrderStatus.awaitingPayment) return order;
    final now = DateTime.now();
    final settled = BillOrder(
      id: order.id,
      reference: order.reference,
      productCode: order.productCode,
      accountNumber: order.accountNumber,
      customerName: order.customerName,
      principal: order.principal,
      fee: order.fee,
      total: order.total,
      status: BillOrderStatus.completed,
      createdAt: order.createdAt,
      channel: order.channel,
      paidAt: now,
      deliveredAt: now,
      billExternalReference: _ref('BIL'),
      savedAccountId: order.savedAccountId,
      propertyId: order.propertyId,
    );
    return _orders[id] = settled;
  }

  @override
  Future<List<BillOrder>> history() async =>
      _orders.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}

/// The launch catalogue in miniature: enough to render every service screen.
const fakeCatalogue = ServiceCatalogue(
  sections: [
    ServiceSection(
      name: 'Cleaning & laundry',
      services: [
        ServiceItem(
          id: 'svc-cleaning',
          slug: 'cleaning',
          name: 'Home cleaning',
          description:
              'Homes and apartments: regular, deep and move-out cleans.',
          section: 'Cleaning & laundry',
          fromPrice: 180,
          packages: [
            ServicePackage(
              id: 'p-std-1',
              slug: 'cleaning-standard-1-bed',
              group: 'Standard clean',
              name: '1 bedroom',
              price: 180,
              durationMinutes: 120,
              includes: ['Floors swept and mopped'],
            ),
            ServicePackage(
              id: 'p-std-2',
              slug: 'cleaning-standard-2-bed',
              group: 'Standard clean',
              name: '2 bedrooms',
              price: 250,
              durationMinutes: 180,
            ),
            ServicePackage(
              id: 'p-sofa',
              slug: 'cleaning-sofa-seat',
              group: 'Sofa cleaning',
              name: 'Sofa cleaning',
              price: 60,
              unitLabel: 'seat',
              maxQuantity: 12,
            ),
          ],
        ),
        ServiceItem(
          id: 'svc-laundry',
          slug: 'laundry',
          name: 'Laundry',
          description: 'Wash, iron and dry cleaning, with pickup and delivery.',
          section: 'Cleaning & laundry',
          fromPrice: 50,
          packages: [
            ServicePackage(
              id: 'p-fold',
              slug: 'laundry-wash-fold',
              group: 'Wash & fold',
              name: 'Wash & fold',
              price: 60,
              unitLabel: 'bag',
              maxQuantity: 10,
            ),
          ],
        ),
      ],
    ),
    ServiceSection(
      name: 'Repairs & maintenance',
      services: [
        ServiceItem(
          id: 'svc-ac',
          slug: 'ac-servicing',
          name: 'AC servicing',
          description:
              'Split and window units: servicing, deep cleans and gas.',
          section: 'Repairs & maintenance',
          fromPrice: 150,
          packages: [
            ServicePackage(
              id: 'p-ac',
              slug: 'ac-servicing-general-service',
              group: 'General service',
              name: 'General service',
              price: 250,
              unitLabel: 'unit',
              maxQuantity: 6,
            ),
          ],
        ),
        ServiceItem(
          id: 'svc-pest',
          slug: 'pest-control',
          name: 'Pest control',
          description: 'Fumigation for mosquitoes, cockroaches and rodents.',
          section: 'Repairs & maintenance',
          fromPrice: 200,
          packages: [
            ServicePackage(
              id: 'p-fum',
              slug: 'pest-control-fumigation-small',
              group: 'General fumigation',
              name: 'Studio to 2 bedrooms',
              price: 400,
            ),
          ],
        ),
      ],
    ),
  ],
);

const fakeAreas = [
  ServiceArea(
    id: 'a-east-legon',
    name: 'East Legon',
    region: 'Greater Accra',
    latitude: 5.635,
    longitude: -0.157,
    radiusKm: 3.5,
  ),
  ServiceArea(
    id: 'a-kwabenya',
    name: 'Kwabenya',
    region: 'Greater Accra',
    latitude: 5.6817,
    longitude: -0.2394,
    radiusKm: 3,
  ),
  ServiceArea(
    id: 'a-madina',
    name: 'Madina',
    region: 'Greater Accra',
    latitude: 5.683,
    longitude: -0.166,
    radiusKm: 3,
  ),
  ServiceArea(
    id: 'a-ahodwo',
    name: 'Ahodwo',
    region: 'Ashanti',
    latitude: 6.666,
    longitude: -1.627,
    radiusKm: 2.5,
  ),
];

/// Stands in for the phone's GPS.
class FakeDeviceLocation extends DeviceLocation {
  const FakeDeviceLocation(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  @override
  Future<({double latitude, double longitude})> current() async =>
      (latitude: latitude, longitude: longitude);
}

/// Books instantly and reports the payment as approved, so flows reach the
/// booking page without a phone.
class FakeServicesApi implements ServicesApi {
  final List<ServiceRequest> _requests = [];

  @override
  Future<ServiceCatalogue> catalogue() async => fakeCatalogue;

  @override
  Future<List<ServiceArea>> areas() async => fakeAreas;

  /// Anything near Kwabenya is Kwabenya; anywhere else isn't served.
  @override
  Future<AreaMatch> locate(double latitude, double longitude) async {
    final kwabenya = fakeAreas.firstWhere((a) => a.name == 'Kwabenya');
    final near =
        (latitude - kwabenya.latitude).abs() < 0.03 &&
        (longitude - kwabenya.longitude).abs() < 0.03;
    return near
        ? AreaMatch(served: true, area: kwabenya, distanceKm: 0.4)
        : const AreaMatch(served: false);
  }

  @override
  Future<ServiceAvailability> availability({
    required String serviceId,
    required String propertyId,
    required DateTime date,
  }) async => ServiceAvailability(
    served: true,
    area: 'East Legon',
    providersNearby: 2,
    slots: [
      for (var hour = 8; hour <= 16; hour += 2)
        ServiceSlot(
          startsAt: DateTime(date.year, date.month, date.day, hour),
          available: true,
        ),
    ],
  );

  @override
  Future<ServiceRequest> book({
    required List<BookingLine> lines,
    required String propertyId,
    required DateTime scheduledAt,
    required String idempotencyKey,
    String? notes,
    List<String> items = const [],
    String? preferredProviderId,
  }) async {
    final total = lines.fold<double>(0, (sum, l) => sum + l.total);
    final request = ServiceRequest(
      id: 'req-${_requests.length + 1}',
      reference: 'GR-${1001 + _requests.length}',
      serviceSlug: 'cleaning',
      serviceName: 'Home cleaning',
      title: lines.first.package.label,
      lines: [
        for (final l in lines)
          RequestLine(
            packageId: l.package.id,
            name: l.package.label,
            unitPrice: l.package.price,
            quantity: l.quantity,
            total: l.total,
          ),
      ],
      total: total,
      area: 'East Legon',
      address: '12 Lagos Avenue',
      scheduledAt: scheduledAt,
      status: ServiceRequestStatus.searching,
      createdAt: DateTime.now(),
      payment: ServicePaymentInfo(
        status: ServicePaymentStatus.paid,
        amount: total,
        payerPhone: '233551234567',
      ),
      canCancel: true,
    );
    _requests.insert(0, request);
    return request;
  }

  @override
  Future<List<ServiceRequest>> requests() async => List.of(_requests);

  @override
  Future<ServiceRequest> request(String id) async =>
      _requests.firstWhere((r) => r.id == id);

  @override
  Future<ServiceRequest> pay(String id) => request(id);

  @override
  Future<ServiceRequest> cancel(String id, {String? reason}) => request(id);

  @override
  Future<ServiceRequest> confirmCompletion(String id) => request(id);

  @override
  Future<ServiceRequest> review(
    String id, {
    required int rating,
    String? comment,
  }) => request(id);
}
