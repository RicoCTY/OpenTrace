# App Review notes — OpenTrace

## Demo account

- Email: `demo@opentrace.app` (placeholder — create before submission)
- OTP / password: provided in App Review notes field at submit time

## Sign in with Apple

Supported as a primary login. Email OTP is also available. Guest mode works offline for walks without an account.

## Account deletion (5.1.1(v))

The `delete-account` function exchanges a fresh Apple `authorizationCode`, revokes the token, deletes storage objects, then deletes the auth user. The current Settings screen does not call it yet. We do not store Apple refresh tokens.

## Location

- Permission: **When In Use** only.
- Used to centre the map and show nearby places while the app is open.
- The app does not record a background location trace.

## User-generated content (1.2)

A blocked-word check on publish (`publish_route`), reporting, blocking, and published contact (`support@opentrace.app`).

## Third-party AI (5.1.2(i))

Route planning and community drafts are sent from the device to **DeepSeek** (`api.deepseek.com`). Settings states that routes are planned with DeepSeek from a curated list of Hong Kong places.

## OpenRice

Users may paste OpenRice links; the app never fetches OpenRice pages automatically.
