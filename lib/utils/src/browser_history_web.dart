import 'dart:js_interop';

import 'package:flutter_web_plugins/url_strategy.dart';

@JS('window.history.state')
external JSAny? get _state;

@JS('window.history.pushState')
external void _pushState(JSAny? state, String title);

@JS('window.addEventListener')
external void _addEventListener(String type, JSFunction listener);

/// Position of the current history entry (0 = the page first opened).
int _step = 0;

int _readStep() {
  final state = _state.dartify();
  if (state is Map && state['lcStep'] is num) {
    return (state['lcStep'] as num).toInt();
  }
  return 0;
}

void listenBrowserBack(void Function() onBack) {
  setUrlStrategy(null); // stop Flutter from also editing the history
  _step = _readStep(); // keeps the position after a page reload
  _addEventListener(
    'popstate',
    ((JSAny? event) {
      final next = _readStep();
      final isBack = next < _step; // ignore the browser's forward button
      _step = next;
      if (isBack) onBack();
    }).toJS,
  );
}

void addHistoryEntry() => _pushState(<String, int>{'lcStep': ++_step}.jsify(), '');