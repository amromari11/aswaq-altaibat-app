import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../home/domain/entities/product.dart';
import '../../../home/presentation/providers/home_providers.dart';

const _key = 'favorite_product_ids';

/// Product ids the shopper hearted, newest first. Kept on the device (no
/// account needed), like the guest's order list.
class FavoritesNotifier extends StateNotifier<List<String>> {
  FavoritesNotifier() : super(const []) {
    _load();
  }

  bool _touched = false;

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getStringList(_key) ?? const [];
      // A heart tapped before the disk answered wins over what was on disk.
      if (!_touched && mounted) state = saved;
    } catch (_) {
      // Storage unavailable: favourites just last for this session.
    }
  }

  bool contains(String productId) => state.contains(productId);

  void toggle(String productId) {
    _touched = true;
    state = state.contains(productId) ? [for (final id in state) if (id != productId) id] : [productId, ...state];
    _save();
  }

  Future<void> _save() async {
    try {
      await (await SharedPreferences.getInstance()).setStringList(_key, state);
    } catch (_) {}
  }
}

final favoritesProvider = StateNotifierProvider<FavoritesNotifier, List<String>>((ref) => FavoritesNotifier());

/// Whether one product is a favourite (rebuilds only that card).
final isFavoriteProvider = Provider.family<bool, String>((ref, productId) {
  return ref.watch(favoritesProvider.select((ids) => ids.contains(productId)));
});

/// The hearted products themselves, for the المفضلة tab.
final favoriteProductsProvider = FutureProvider<List<Product>>((ref) {
  final ids = ref.watch(favoritesProvider);
  return ref.watch(homeRepositoryProvider).fetchProductsByIds(ids);
});
