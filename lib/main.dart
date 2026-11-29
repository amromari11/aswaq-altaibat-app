import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/app_config.dart';
import 'core/notifications/local_notifications_service.dart';
import 'core/notifications/push_registration_service.dart';
import 'core/router/app_router.dart';
import 'core/supabase/supabase_providers.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/cart/presentation/providers/cart_abandonment_provider.dart';
import 'features/cart/presentation/providers/cart_provider.dart';
import 'features/driver/domain/entities/driver_profile.dart';
import 'features/driver/presentation/providers/driver_providers.dart';
import 'features/location/presentation/providers/location_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    // Still the anon/public key — `publishableKey` is just this version of
    // supabase_flutter's current parameter name for it (anonKey is
    // deprecated but holds the same value).
    publishableKey: AppConfig.supabaseAnonKey,
  );

  // Notification permission can be denied by the user or unavailable on a
  // given platform/emulator — never let that block the app from starting.
  try {
    await LocalNotificationsService.instance.initialize();
  } catch (_) {
    // Abandoned-cart reminders just won't fire this session; everything
    // else works fine without them.
  }

  // Created manually (rather than a plain `ProviderScope`) so an
  // already-authenticated cold start — a restored Supabase session — can
  // pull the saved cart down before the first frame. `ref.listen` inside a
  // widget's build only fires on *changes*, so it can't see this case on
  // its own; see the sign-in/sign-out listener in AswaqAltaibatApp.build.
  final container = ProviderContainer();
  if (container.read(currentUserProvider) != null) {
    unawaited(container.read(cartProvider.notifier).hydrateFromServer());
    unawaited(container.read(savedAddressesProvider.notifier).hydrateFromServer());
  }

  // Push registration runs in the background: it must never delay or break startup.
  unawaited(container.read(pushRegistrationServiceProvider).start());

  runApp(UncontrolledProviderScope(container: container, child: const AswaqAltaibatApp()));
}

class AswaqAltaibatApp extends ConsumerWidget {
  const AswaqAltaibatApp({super.key});

  /// Checks the freshly signed-in user's role; a lookup failure just leaves
  /// them where they are (the account tab still links to driver mode).
  static Future<void> _openDriverModeIfDriver(WidgetRef ref) async {
    try {
      final profile = await ref.read(driverProfileProvider.future);
      if (profile.isDriver) ref.read(appRouterProvider).go('/driver');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    // Alive for the app's lifetime — see the provider's own doc comment.
    ref.watch(cartAbandonmentWatcherProvider);

    // Sign-in during the session merges the guest's cart and addresses into
    // the account (the already-authenticated-at-launch case is handled once
    // in main(), above). This is also the single place that navigates after
    // a successful sign-in, for every auth method (Google today, any future
    // one); the login page itself just waits for this.
    //
    // /login is always *pushed* (from checkout's optional "سجّل الدخول" link
    // or the account tab), so popping it returns to that exact screen with
    // its state intact. Only if
    // there's nothing to pop (e.g. web, where the OAuth redirect reloads the
    // page) does it fall back to pendingRedirectProvider or /home.
    // Sign-out clears local cart/address state only, without touching the
    // saved server-side copies.
    // A driver lands in driver mode as soon as their role is known. On a cold
    // start with an expired session the first lookup can fail; the profile is
    // fetched again once Supabase refreshes the session, and this catches it.
    ref.listen<AsyncValue<DriverProfile>>(driverProfileProvider, (previous, next) {
      final router = ref.read(appRouterProvider);
      if (shouldOpenDriverMode(previous, next, router.routerDelegate.currentConfiguration.uri.path)) {
        router.go('/driver');
      }
    });

    ref.listen<User?>(currentUserProvider, (previous, next) {
      // The same device now belongs to someone else (or to a guest again).
      if (previous?.id != next?.id) {
        unawaited(ref.read(pushRegistrationServiceProvider).refreshRegistration());
      }
      if (previous == null && next != null) {
        ref.read(cartProvider.notifier).hydrateFromServer();
        ref.read(savedAddressesProvider.notifier).hydrateFromServer();
        final redirectTo = ref.read(pendingRedirectProvider);
        ref.read(pendingRedirectProvider.notifier).state = null;
        final router = ref.read(appRouterProvider);
        final onLogin = router.routerDelegate.currentConfiguration.uri.path == '/login';
        if (onLogin && router.canPop()) {
          router.pop();
        } else if (onLogin) {
          router.go(redirectTo ?? '/home');
        }
        // A driver account goes straight to driver mode (customers stay put).
        unawaited(_openDriverModeIfDriver(ref));
      } else if (previous != null && next == null) {
        ref.read(cartProvider.notifier).clearLocalOnly();
        ref.read(savedAddressesProvider.notifier).clearLocalOnly();
        ref.read(selectedAddressIdProvider.notifier).state = null;
      }
    });

    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: router,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      // Global*, not Default* — Default* only ever renders English
      // regardless of `locale`/`supportedLocales`. This app needs real
      // Arabic strings for built-in widgets (date pickers, dialog
      // buttons, text-selection toolbar, ...).
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        // RTL app-wide regardless of device locale — Aswaq Altaibat is
        // Arabic-first, not a localized-by-device-setting app.
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
