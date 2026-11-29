import 'package:aswaq_altaibat/core/supabase/supabase_providers.dart';
import 'package:aswaq_altaibat/features/location/data/repositories/addresses_repository.dart';
import 'package:aswaq_altaibat/features/location/domain/entities/delivery_zone.dart';
import 'package:aswaq_altaibat/features/location/domain/entities/saved_address.dart';
import 'package:aswaq_altaibat/features/location/presentation/providers/location_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

const _newZarqa = DeliveryZone(
  id: 'c3d625fe-22d7-44e6-bb43-b0ac1318840c',
  nameAr: 'الزرقاء الجديدة',
  deliveryFeeJod: 1.5,
  minOrderJod: 7,
  etaMinutes: 35,
);

SavedAddress _address(String id, {bool isDefault = false}) =>
    SavedAddress(id: id, label: 'L$id', zoneId: _newZarqa.id, details: 'details', isDefault: isDefault);

const _user = User(
  id: 'user-1',
  appMetadata: {},
  userMetadata: {},
  aud: 'authenticated',
  createdAt: '2026-10-25T00:00:00Z',
);

/// Records calls and plays the server: assigns ids on insert.
class _FakeAddressesRepository implements AddressesRepository {
  final calls = <String>[];
  var _next = 0;

  @override
  Future<SavedAddress> insert(String userId, SavedAddress address) async {
    calls.add('insert:$userId');
    return address.copyWith(id: 'srv-${_next++}', isPersisted: true);
  }

  @override
  Future<SavedAddress> update(SavedAddress address) async {
    calls.add('update:${address.id}');
    return address;
  }

  @override
  Future<void> setDefault(String id) async => calls.add('setDefault:$id');

  @override
  Future<void> delete(String id) async => calls.add('delete:$id');

  @override
  Future<List<SavedAddress>> fetch(String userId) async => const [];
}

ProviderContainer _container({User? user, AddressesRepository? repo}) {
  final container = ProviderContainer(overrides: [
    currentUserProvider.overrideWithValue(user),
    if (repo != null) addressesRepositoryProvider.overrideWithValue(repo),
  ]);
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('the row sent to user_addresses fills the legacy title and allows no pin', () {
    const a = SavedAddress(id: 'x', label: 'المنزل', zoneId: 'z1', details: 'شارع الجيش');
    final row = a.toRow();
    expect(row['title'], 'المنزل', reason: 'live NOT NULL column with no default (23502 without it)');
    expect(row['label'], 'المنزل');
    expect(row.containsKey('latitude') && row['latitude'] == null && row['longitude'] == null, isTrue,
        reason: 'no map pin: both coordinates null, which the table allows');
    expect(row.containsKey('user_id'), isFalse, reason: 'the repository adds the signed-in user id');
  });

  group('SavedAddressesNotifier (guest)', () {
    test('first address becomes default; flagging another moves the default', () async {
      final n = _container().read(savedAddressesProvider.notifier);
      await n.upsert(_address('a'));
      expect(n.state.single.isDefault, isTrue);

      await n.upsert(_address('b', isDefault: true));
      expect(n.state.where((a) => a.isDefault).map((a) => a.id), ['b']);
    });

    test('removing the default promotes another address', () async {
      final n = _container().read(savedAddressesProvider.notifier);
      await n.upsert(_address('a'));
      await n.upsert(_address('b'));
      n.remove('a');
      expect(n.state.single.id, 'b');
      expect(n.state.single.isDefault, isTrue);
    });

    test('upsert with an existing id replaces instead of duplicating', () async {
      final n = _container().read(savedAddressesProvider.notifier);
      await n.upsert(_address('a'));
      await n.upsert(_address('a').copyWith(label: 'edited'));
      expect(n.state, hasLength(1));
      expect(n.state.single.label, 'edited');
    });
  });

  group('SavedAddressesNotifier (signed in)', () {
    test('new address is inserted server-side and keeps the server id', () async {
      final repo = _FakeAddressesRepository();
      final n = _container(user: _user, repo: repo).read(savedAddressesProvider.notifier);

      await n.upsert(_address('local'));

      expect(repo.calls, ['insert:user-1']);
      expect(n.state.single.id, 'srv-0');
      expect(n.state.single.isPersisted, isTrue);
    });

    test('edit, set-default and delete of persisted rows go to the server', () async {
      final repo = _FakeAddressesRepository();
      final n = _container(user: _user, repo: repo).read(savedAddressesProvider.notifier);
      await n.upsert(_address('x'));
      await n.upsert(_address('y'));
      repo.calls.clear();

      await n.upsert(n.state.first.copyWith(label: 'edited'));
      n.setDefault('srv-1');
      n.remove('srv-1'); // the default → srv-0 is promoted

      expect(repo.calls, ['update:srv-0', 'setDefault:srv-1', 'setDefault:srv-0', 'delete:srv-1']);
      expect(n.state.single.isDefault, isTrue);
    });

    test('a guest never touches the server', () async {
      final repo = _FakeAddressesRepository();
      final n = _container(repo: repo).read(savedAddressesProvider.notifier);
      await n.upsert(_address('a'));
      n.remove('a');
      expect(repo.calls, isEmpty);
    });
  });
}
