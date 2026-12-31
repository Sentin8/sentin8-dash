// SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
// SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
// SPDX-FileCopyrightText: Copyright Contributors to the Sentin8:Dash
// SPDX-License-Identifier: Apache-2.0

// Sentin8 Dash - Test bridge for e2e automation.
//
// E2e tests interact with the app ONLY through the UI - clicking
// buttons, typing into fields, and calling these test bridge functions
// which trigger the same Flutter widget code as clicking the submit
// button. No direct API/fetch calls are made from the test.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;

// Global handler for creating App store listings.
// Set by AppStorePage's initState.
// Args: (appName, appSlug, description, backendUrl, scopes?, roles?, defaultSignupRole?)
//   - scopes: optional comma- or space-separated OAuth scopes
//   - roles: optional newline-separated role defs (`name:scope1,scope2`)
//   - defaultSignupRole: optional role name to mark as default signup
void Function(
  String,
  String,
  String,
  String, [
  String?,
  String?,
  String?,
])? _createListingHandler;

// Last created listing ID - set by AppStorePage after _createListing()
// completes. Read by e2e tests via window.sentin8TestLastListingId.
String? _lastListingId;

// Current Command conversation ID from a server-accepted UI response.
String? _commandConversationId;

// Panel transcript length after the last accepted turn - read by e2e tests
// through window.sentin8TestGetCommandPanelSends. Proves the right-side
// Command Center panel drove the chat contract (DESIGN.md §5.1).
int _commandPanelSends = 0;

// Panel open state and width (DESIGN.md §5.1) - read by e2e tests through
// window.sentin8TestGetCommandPanelOpen / -Width.
bool _commandPanelOpen = true;
double _commandPanelWidth = 380;

// Last route name the Navigator generated - set by main.dart's
// _generateRoute. Read by e2e tests via window.sentin8TestGetLastRoute:
// the authoritative view of which page the app is actually showing
// (the browser URL can lag the Navigator on programmatic pushes).
String? _lastRoute;

// Called by the Flutter app in main() to expose the bridge on window.
void registerTestBridge() {
  final w = web.window as JSObject;

  // window.sentin8TestCreateListing = function(appName, appSlug, description,
  //     backendUrl, scopes?, roles?, defaultSignupRole?) { ... }
  w.setProperty(
    'sentin8TestCreateListing'.toJS,
    ((String appName, String appSlug, String description, String backendUrl,
        [String? scopes, String? roles, String? defaultSignupRole]) {
      if (_createListingHandler != null) {
        _createListingHandler!(appName, appSlug, description, backendUrl,
            scopes, roles, defaultSignupRole);
        return true;
      }
      return false;
    }).toJS,
  );

  // window.sentin8TestGetLastListingId = function() { return _lastListingId; }
  w.setProperty(
    'sentin8TestGetLastListingId'.toJS,
    (() {
      return _lastListingId ?? '';
    }).toJS,
  );

  // window.sentin8TestGetCommandConversationId = function() { ... }
  w.setProperty(
    'sentin8TestGetCommandConversationId'.toJS,
    (() {
      return _commandConversationId ?? '';
    }).toJS,
  );

  // window.sentin8TestGetLastRoute = function() { return _lastRoute; }
  w.setProperty(
    'sentin8TestGetLastRoute'.toJS,
    (() {
      return _lastRoute ?? '';
    }).toJS,
  );

  // window.sentin8TestGetCommandPanelSends = function() { ... }
  w.setProperty(
    'sentin8TestGetCommandPanelSends'.toJS,
    (() {
      return _commandPanelSends;
    }).toJS,
  );

  // window.sentin8TestGetCommandPanelOpen = function() { ... }
  w.setProperty(
    'sentin8TestGetCommandPanelOpen'.toJS,
    (() {
      return _commandPanelOpen;
    }).toJS,
  );

  // window.sentin8TestGetCommandPanelWidth = function() { ... }
  w.setProperty(
    'sentin8TestGetCommandPanelWidth'.toJS,
    (() {
      return _commandPanelWidth;
    }).toJS,
  );

  // window.sentin8TestSignOut = function() { AuthProvider.signOut(); }
  // This triggers the same sign-out flow as clicking "Sign Out" in
  // the user menu (BFF /auth/sign-out + Auth /v1/sign-out + redirect
  // to /sign-in). Used by e2e tests that can't reliably click the
  // GestureDetector-wrapped user menu in semantics.
  w.setProperty(
    'sentin8TestSignOut'.toJS,
    (() {
      signOutViaBridge();
      return true;
    }).toJS,
  );
}

// Bridge handler for sentin8TestSignOut. Set by main() to call
// AuthProvider.instance.signOut(). The handler is null by default
// so the test bridge is a no-op until main() wires it up.
void Function()? _signOutBridgeHandler;

/// Set the last route name (called by main.dart's _generateRoute).
void setLastRouteBridge(String name) {
  _lastRoute = name;
}

/// Publish the Command conversation ID only after Command accepts the state.
void setCommandConversationBridge(String id) {
  _commandConversationId = id;
}

/// Publish the panel transcript length after the last accepted turn.
void setCommandPanelSendBridge(int count) {
  _commandPanelSends = count;
}

/// Publish the panel open/collapsed state.
void setCommandPanelOpenBridge(bool open) {
  _commandPanelOpen = open;
}

/// Publish the panel width (after a grip drag).
void setCommandPanelWidthBridge(int width) {
  _commandPanelWidth = width.toDouble();
}

/// Set the sign-out bridge handler. Called by main() after AuthProvider
/// is available. e2e tests call window.sentin8TestSignOut() to sign out
/// the same way as clicking the user menu → "Sign Out" item.
void setSignOutBridgeHandler(void Function()? handler) {
  _signOutBridgeHandler = handler;
}

void signOutViaBridge() {
  if (_signOutBridgeHandler != null) {
    _signOutBridgeHandler!();
  }
}

/// Set the handler for sentin8TestCreateListing. Called by AppStorePage.
void setCreateListingHandler(
  void Function(
    String,
    String,
    String,
    String, [
    String?,
    String?,
    String?,
  ])? handler,
) {
  _createListingHandler = handler;
}

/// Set the last created listing ID. Called by AppStorePage after creation.
void setLastListingId(String? id) {
  _lastListingId = id;
}
