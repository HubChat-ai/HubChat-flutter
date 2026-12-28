# Changelog

## Unreleased
- The license is now Apache License 2.0. Versions up to 1.1.0 stay under the MIT License.

## 1.1.0
- Android back closes the chat panel when `HubChat` is used in `MaterialApp.builder`.
- `identify()` and `logout()` called while the page is still loading are no longer lost.
- A page that failed to load (for example offline) is loaded again on the next `open()`.
- `onExternalLink` hands links to other sites and apps to your code.
- Requires Flutter 3.27, which the package already needed to compile.
- Includes everything listed under 1.0.3 and 1.0.4, which were not published.

## 1.0.4
- `identify()` and `logout()` for logged-in users (name, mobile, email, national code, custom data, signed with HMAC).

## 1.0.3
- `setScreen()` shows operators which app screen the user is on.
- Redesigned contact info card inside the chat panel (server side).

## 1.0.2
- Documentation for users.

## 1.0.1
- Package metadata and example for pub.dev.

## 1.0.0
- First release.
