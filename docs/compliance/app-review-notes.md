# App Review notes — WalkTogether

## Demo account

- Email: `demo@walktogether.app` (placeholder — create before submission)
- OTP / password: provided in App Review notes field at submit time

## Sign in with Apple

Supported as a primary login. Email OTP is also available. Guest mode works offline for walks without an account.

## Account deletion (5.1.1(v))

Settings → Delete account. Apple users re-authenticate; the fresh `authorizationCode` is sent to our `delete-account` function, which exchanges and **revokes** the Apple token, deletes storage objects, then deletes the auth user (cascading rows). We do not store Apple refresh tokens.

## Location — walk sessions

- Permission: **When In Use** only (no Always in v1).
- Purpose string explains walk sessions and precise location for accurate cell progress.
- Background recording uses `CLBackgroundActivitySession` while a user-started walk is active (screen may lock). Sessions end after prolonged stationary time or a maximum duration.
- Server stores **geohash-7 cells + day**, never GPS traces.

## User-generated content (1.2)

Filtering (Azure AI Content Safety), reporting, blocking, published contact (`support@walktogether.app`), and terms / community guidelines acceptance before first publish.

## Third-party AI (5.1.2(i))

Before the first AI plan, a consent sheet explains that the rounded start point, preferences and optional note are sent to **Microsoft Azure OpenAI**, are not used for training under our `store: false` configuration, and that consent is revocable in Settings. Without consent, a non-AI “Classic plan” remains available.

## OpenRice

Users may paste OpenRice links; the app never fetches OpenRice pages automatically.
