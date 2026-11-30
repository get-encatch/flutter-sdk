// EncatchConfig.skippedScreens: screens the navigator observer reports that are
// never sent automatically (as React Native's skippedRoutes and the native
// SDKs' skippedScreens).
import 'package:encatch_flutter/encatch_flutter.dart';
import 'package:encatch_flutter/src/internals.dart' as internals;
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/harness.dart';

List<String?> _screens(List<FakeRequest> requests) =>
    requests.map((r) => r.screen).toList();

List<String?> _sent(FakeApi api) => _screens(api.of('track-screen'));

const _skip = ['/payment', '/Splash'];

/// Navigator above the provider: the first screen is pushed before
/// `Encatch.init` has been called. [beforeProvider] runs when the first route
/// builds, just before the provider (and so init) is created.
Future<void> _launchWithProviderBelowNavigator(
  WidgetTester tester,
  FakeApi api, {
  required String firstScreen,
  required List<String> skippedScreens,
  void Function()? beforeProvider,
}) async {
  await prepareSdk(api);
  internals.autoTrackScreen = null;
  var done = false;
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF000000),
      navigatorObservers: [EncatchNavigatorObserver()],
      initialRoute: firstScreen,
      onGenerateRoute: (settings) => PageRouteBuilder<void>(
        settings: settings,
        pageBuilder: (_, _, _) {
          if (settings.name != firstScreen) return const SizedBox();
          if (!done) {
            done = true;
            beforeProvider?.call();
          }
          return EncatchProvider(
            apiKey: defaultApiKey,
            config: EncatchConfig(
              apiBaseUrl: fakeBaseUrl,
              skippedScreens: skippedScreens,
            ),
            child: const SizedBox(),
          );
        },
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 2));
}

Future<void> _close(WidgetTester tester) async {
  await stopSdk();
  await tester.pumpWidget(const SizedBox());
}

void main() {
  testWidgets('a screen in the list is not sent; the others are', (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(tester, api, skippedScreens: _skip);
    await app.go(tester, '/home');
    await app.go(tester, '/payment');
    await app.go(tester, '/orders');

    expect(_sent(api), ['/login', '/home', '/orders']);
    await app.close(tester);
  });

  testWidgets('names are compared ignoring case', (tester) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(tester, api, skippedScreens: _skip);
    await app.go(tester, '/splash');
    await app.go(tester, '/PAYMENT');
    await app.go(tester, '/home');

    expect(_sent(api), ['/login', '/home']);
    await app.close(tester);
  });

  testWidgets('the first screen, pushed while init runs, is not sent', (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(
      tester,
      api,
      skippedScreens: _skip,
      firstScreen: '/splash',
    );
    expect(api.count('track-screen'), 0);
    await app.go(tester, '/home');

    expect(_sent(api), ['/home']);
    await app.close(tester);
  });

  testWidgets(
    'a skipped screen still counts as a move: skipped, back home, then '
    'another screen is sent',
    (tester) async {
      final api = FakeApi();
      final app = TestApp();
      await app.launch(
        tester,
        api,
        skippedScreens: ['/rp-ops-skipped'],
        firstScreen: '/',
      );
      await app.go(tester, '/rp-ops-skipped');
      await app.back(tester);
      await app.go(tester, '/rp-ops');

      expect(_sent(api), ['/rp-ops']);
      await app.close(tester);
    },
  );

  testWidgets('back from a skipped screen: the screen before is sent again', (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(tester, api, skippedScreens: _skip);
    await app.go(tester, '/home');
    await app.go(tester, '/payment');
    await app.back(tester);

    expect(_sent(api), ['/login', '/home', '/home']);
    await app.close(tester);
  });

  testWidgets('the root route in the list is skipped with trackRootRoute', (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp(trackRootRoute: true);
    await app.launch(tester, api, skippedScreens: ['/'], firstScreen: '/');
    await app.go(tester, '/home');
    await app.back(tester);

    expect(_sent(api), ['/home']);
    await app.close(tester);
  });

  testWidgets("the app's own trackScreen is sent, even for a skipped name", (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(tester, api, skippedScreens: _skip);
    await app.go(tester, '/payment');
    Encatch.trackScreen('/payment');
    await tester.pump(const Duration(seconds: 2));

    expect(_sent(api), ['/login', '/payment']);
    await app.close(tester);
  });

  testWidgets(
    'on a skipped screen, the screen before it stays the current one',
    (tester) async {
      final api = FakeApi();
      final app = TestApp();
      await app.launch(tester, api, skippedScreens: _skip);
      await app.go(tester, '/home');
      await app.go(tester, '/payment');
      Encatch.trackEvent('paid');
      await tester.pump(const Duration(seconds: 2));

      expect(_screens(api.of('track-event')), ['/home']);
      await app.close(tester);
    },
  );

  testWidgets('startSession() on a skipped screen sends the screen before it', (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(tester, api, skippedScreens: _skip);
    await app.go(tester, '/home');
    await app.go(tester, '/payment');
    await Encatch.startSession();
    await tester.pump(const Duration(seconds: 2));

    expect(_sent(api), ['/login', '/home', '/home']);
    await app.close(tester);
  });

  testWidgets(
    'a visitor (autoStartVisitorSession false) signs in on a skipped screen: '
    'the screen before it is sent',
    (tester) async {
      final api = FakeApi();
      final app = TestApp();
      await app.launch(
        tester,
        api,
        autoStartVisitorSession: false,
        skippedScreens: _skip,
      );
      await app.go(tester, '/home');
      await app.go(tester, '/payment');
      Encatch.identifyUser('alice');
      await tester.pump(const Duration(seconds: 2));

      expect(_screens(requestsAs(api, 'alice', 'track-screen')), ['/home']);
      expect(_sent(api), isNot(contains('/payment')));
      await app.close(tester);
    },
  );

  testWidgets(
    'a visitor (autoStartVisitorSession false) on a skipped first screen '
    'signs in: no screen is sent',
    (tester) async {
      final api = FakeApi();
      final app = TestApp();
      await app.launch(
        tester,
        api,
        autoStartVisitorSession: false,
        skippedScreens: _skip,
        firstScreen: '/splash',
      );
      Encatch.identifyUser('alice');
      await tester.pump(const Duration(seconds: 2));

      expect(api.count('identify-user', status: 200), 1);
      expect(api.count('track-screen'), 0);
      await app.close(tester);
    },
  );

  test("the app's own trackScreen before init is sent, even for a skipped "
      'name', () {
    fakeAsync((async) {
      final api = FakeApi();
      prepareSdk(api);
      async.flushMicrotasks();
      Encatch.trackScreen('/payment');
      Encatch.init(
        defaultApiKey,
        config: const EncatchConfig(
          apiBaseUrl: fakeBaseUrl,
          skippedScreens: _skip,
        ),
      );
      async.elapse(const Duration(seconds: 2));
      try {
        expect(_sent(api), ['/payment']);
      } finally {
        stopSdk();
        async.flushMicrotasks();
      }
    });
  });

  testWidgets('without a list, every named screen is sent as before', (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(tester, api);
    await app.go(tester, '/payment');
    await app.go(tester, '/splash');

    expect(_sent(api), ['/login', '/payment', '/splash']);
    await app.close(tester);
  });

  // --- Before init finishes, and the session --------------------------------

  testWidgets(
    'own trackScreen before init, then the observer reports a skipped '
    'first screen while init runs: the own call is still sent',
    (tester) async {
      final api = FakeApi();
      final app = TestApp();
      await prepareSdk(api);
      Encatch.trackScreen('Launch');
      await tester.pumpWidget(
        app.build(skippedScreens: _skip, firstScreen: '/splash'),
      );
      await tester.pump(const Duration(seconds: 2));

      expect(_sent(api), ['Launch']);
      await app.close(tester);
    },
  );

  testWidgets('own trackScreen of a LISTED name before init, then the observer '
      'reports that same screen while init runs: the own call is still sent', (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp();
    await prepareSdk(api);
    Encatch.trackScreen('/splash');
    await tester.pumpWidget(
      app.build(skippedScreens: _skip, firstScreen: '/splash'),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(_sent(api), ['/splash']);
    await app.close(tester);
  });

  testWidgets(
    'navigator above the provider: observer saw the skipped screen before '
    'init was called, then the app tracks it itself: the own call is sent',
    (tester) async {
      final api = FakeApi();
      await _launchWithProviderBelowNavigator(
        tester,
        api,
        firstScreen: '/splash',
        skippedScreens: _skip,
        beforeProvider: () => Encatch.trackScreen('/splash'),
      );
      expect(_sent(api), ['/splash']);
      await _close(tester);
    },
  );

  testWidgets(
    'navigator above the provider: a skipped first screen seen before '
    'init was called is not sent',
    (tester) async {
      final api = FakeApi();
      await _launchWithProviderBelowNavigator(
        tester,
        api,
        firstScreen: '/splash',
        skippedScreens: _skip,
      );
      expect(_sent(api), isEmpty);
      await _close(tester);
    },
  );

  testWidgets(
    'a launch onto a skipped screen sends no screen, not even the route '
    'pushed under it (as React Native)',
    (tester) async {
      final api = FakeApi();
      final app = TestApp();
      await app.launch(
        tester,
        api,
        skippedScreens: ['/home/payment'],
        firstScreen: '/home/payment',
      );
      Encatch.trackEvent('paid');
      await tester.pump(const Duration(seconds: 2));

      expect(_sent(api), isEmpty);
      expect(_screens(api.of('track-event')), [null]);
      await app.close(tester);
    },
  );

  testWidgets(
    'the same launch with the navigator above the provider: no screen either',
    (tester) async {
      final api = FakeApi();
      await _launchWithProviderBelowNavigator(
        tester,
        api,
        firstScreen: '/home/payment',
        skippedScreens: ['/home/payment'],
      );
      Encatch.trackEvent('paid');
      await tester.pump(const Duration(seconds: 2));

      expect(_sent(api), isEmpty);
      expect(_screens(api.of('track-event')), [null]);
      await _close(tester);
    },
  );

  testWidgets(
    'trackRootRoute on, launch onto a skipped splash: "/" under it is sent '
    'only once the splash is gone',
    (tester) async {
      final api = FakeApi();
      final app = TestApp(trackRootRoute: true);
      await app.launch(
        tester,
        api,
        skippedScreens: ['/splash'],
        firstScreen: '/splash',
      );
      expect(_sent(api), isEmpty);
      await app.back(tester);

      expect(_sent(api), ['/']);
      await app.close(tester);
    },
  );

  testWidgets(
    'init finished before the navigator mounts: a launch onto a skipped '
    'splash sends no screen, not even "/" under it',
    (tester) async {
      final api = FakeApi();
      final app = TestApp(trackRootRoute: true);
      await prepareSdk(api);
      await Encatch.init(
        defaultApiKey,
        config: const EncatchConfig(
          apiBaseUrl: fakeBaseUrl,
          skippedScreens: ['/splash'],
        ),
      );
      await tester.pumpWidget(
        app.build(skippedScreens: ['/splash'], firstScreen: '/splash'),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(_sent(api), isEmpty);
      await app.back(tester);

      expect(_sent(api), ['/']);
      await app.close(tester);
    },
  );

  testWidgets(
    'init finished before the navigator mounts: a deep link onto a skipped '
    'screen sends no screen',
    (tester) async {
      final api = FakeApi();
      final app = TestApp();
      await prepareSdk(api);
      await Encatch.init(
        defaultApiKey,
        config: const EncatchConfig(
          apiBaseUrl: fakeBaseUrl,
          skippedScreens: ['/home/payment'],
        ),
      );
      await tester.pumpWidget(
        app.build(
          skippedScreens: ['/home/payment'],
          firstScreen: '/home/payment',
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(_sent(api), isEmpty);
      await app.back(tester);

      expect(_sent(api), ['/home']);
      await app.close(tester);
    },
  );

  testWidgets(
    'init finished before the navigator mounts, no list: a deep link sends '
    'every route, as before',
    (tester) async {
      final api = FakeApi();
      final app = TestApp();
      await prepareSdk(api);
      await Encatch.init(
        defaultApiKey,
        config: const EncatchConfig(apiBaseUrl: fakeBaseUrl),
      );
      await tester.pumpWidget(app.build(firstScreen: '/home/payment'));
      await tester.pump(const Duration(seconds: 2));

      expect(_sent(api), ['/home', '/home/payment']);
      await app.close(tester);
    },
  );

  test('two init calls in flight, the second with the list: a listed screen '
      'reported between them is not sent', () {
    fakeAsync((async) {
      final api = FakeApi();
      prepareSdk(api);
      async.flushMicrotasks();
      try {
        Encatch.init(
          defaultApiKey,
          config: const EncatchConfig(apiBaseUrl: fakeBaseUrl),
        );
        internals.autoTrackScreen!('/splash');
        Encatch.init(
          defaultApiKey,
          config: const EncatchConfig(
            apiBaseUrl: fakeBaseUrl,
            skippedScreens: _skip,
          ),
        );
        async.elapse(const Duration(seconds: 2));
        expect(_sent(api), isEmpty);
      } finally {
        stopSdk();
        async.flushMicrotasks();
      }
    });
  });

  testWidgets('stopSession, /home, /payment, startSession: /home is sent', (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(tester, api, skippedScreens: _skip);
    await Encatch.stopSession();
    await app.go(tester, '/home');
    await app.go(tester, '/payment');
    expect(_sent(api), ['/login']);
    await Encatch.startSession();
    await tester.pump(const Duration(seconds: 2));

    expect(_sent(api), ['/login', '/home']);
    await app.close(tester);
  });

  testWidgets('pushReplacement onto a skipped screen and off it', (
    tester,
  ) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(tester, api, skippedScreens: _skip);
    app.navigator.currentState!.pushReplacementNamed('/payment');
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await Encatch.startSession();
    await tester.pump(const Duration(seconds: 2));
    app.navigator.currentState!.pushReplacementNamed('/orders');
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(_sent(api), ['/login', '/login', '/orders']);
    await app.close(tester);
  });

  testWidgets('the list survives clearAll and resetUser', (tester) async {
    final api = FakeApi();
    final app = TestApp();
    await app.launch(tester, api, skippedScreens: _skip);
    await Encatch.clearAll();
    await app.go(tester, '/payment');
    await Encatch.startSession();
    await tester.pump(const Duration(seconds: 2));
    await Encatch.resetUser();
    await app.go(tester, '/splash');
    await app.go(tester, '/home');

    expect(_sent(api), isNot(contains('/payment')));
    expect(_sent(api), isNot(contains('/splash')));
    expect(_sent(api).last, '/home');
    await app.close(tester);
  });

  // --- Same handler: navigate, then an SDK call. The order is as without a
  // list: the screen first.
  for (final list in [null, _skip]) {
    final label = list == null ? 'no list' : 'with a list';
    group('$label, navigate then a call in the same handler', () {
      testWidgets('own trackScreen: the own name wins', (tester) async {
        final api = FakeApi();
        final app = TestApp();
        await app.launch(tester, api, skippedScreens: list);
        app.navigator.currentState!.pushNamed('/details');
        Encatch.trackScreen('Details');
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        Encatch.trackEvent('opened');
        await tester.pump(const Duration(seconds: 2));

        expect(_sent(api), ['/login', '/details', 'Details']);
        expect(_screens(api.of('track-event')), ['Details']);
        await app.close(tester);
      });

      testWidgets('trackEvent: the screen is sent first', (tester) async {
        final api = FakeApi();
        final app = TestApp();
        await app.launch(tester, api, skippedScreens: list);
        app.navigator.currentState!.pushNamed('/details');
        Encatch.trackEvent('opened');
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        final order = api.requests
            .where(
              (r) =>
                  r.endpoint == 'track-screen' || r.endpoint == 'track-event',
            )
            .map((r) => '${r.endpoint} ${r.screen}')
            .toList();
        expect(order, [
          'track-screen /login',
          'track-screen /details',
          'track-event /details',
        ]);
        await app.close(tester);
      });

      testWidgets('clearAll: the new screen is still sent', (tester) async {
        final api = FakeApi();
        final app = TestApp();
        await app.launch(tester, api, skippedScreens: list);
        app.navigator.currentState!.pushNamed('/login2');
        Encatch.clearAll();
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        expect(_sent(api), contains('/login2'));
        await app.close(tester);
      });

      testWidgets('stopSession: the screen is sent before the stop', (
        tester,
      ) async {
        final api = FakeApi();
        final app = TestApp();
        await app.launch(tester, api, skippedScreens: list);
        app.navigator.currentState!.pushNamed('/details');
        Encatch.stopSession();
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        expect(_sent(api), ['/login', '/details']);
        await app.close(tester);
      });

      testWidgets('identifyUser: the screen is sent as the visitor', (
        tester,
      ) async {
        final api = FakeApi();
        final app = TestApp();
        await app.launch(tester, api, skippedScreens: list);
        app.navigator.currentState!.pushNamed('/details');
        Encatch.identifyUser('alice');
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        expect(_screens(visitorRequests(api, 'track-screen')), [
          '/login',
          '/details',
        ]);
        expect(requestsAs(api, 'alice', 'track-screen'), isEmpty);
        await app.close(tester);
      });
    });
  }
}
