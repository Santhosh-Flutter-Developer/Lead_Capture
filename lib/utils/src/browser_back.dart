// Web: browser / phone-browser back button.
//
// Flutter's own URL handling is switched off and the app manages the browser
// history itself: one entry for every tab or page the user opens. Pressing
// back removes one entry and runs a normal "back" inside the app.
import 'package:flutter/widgets.dart';

import 'browser_history_stub.dart'
    if (dart.library.js_interop) 'browser_history_web.dart';

/// Call once, before runApp.
void initBrowserBack(GlobalKey<NavigatorState> navigator) {
  listenBrowserBack(() {
    debugPrint('Browser back pressed');
    navigator.currentState?.maybePop();
  });
}

/// Call after the user moves forward (new tab or page).
void recordBrowserStep() => addHistoryEntry();

/// Records every page / dialog opened on a navigator.
class BrowserStepObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && (route is PageRoute || route is PopupRoute)) {
      recordBrowserStep();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute is PageRoute) recordBrowserStep();
  }
}