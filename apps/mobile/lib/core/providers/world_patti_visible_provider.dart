import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kWorldPattiVisibleKey = 'world_patti_visible';

/// Whether this phone shows world flying banners. Default on.
final worldPattiVisibleProvider =
    StateNotifierProvider<WorldPattiVisibleController, bool>(
      (ref) => WorldPattiVisibleController(),
    );

class WorldPattiVisibleController extends StateNotifier<bool> {
  WorldPattiVisibleController() : super(true) {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getBool(kWorldPattiVisibleKey);
      if (stored != null && stored != state) state = stored;
    } catch (_) {}
  }

  Future<void> setVisible(bool visible) async {
    if (state != visible) state = visible;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kWorldPattiVisibleKey, visible);
    } catch (_) {}
  }
}
