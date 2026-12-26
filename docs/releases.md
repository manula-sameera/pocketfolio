# Versions, releases and updates

## Version

`version` in `pubspec.yaml` is the only place that holds the version, for example `0.1.2+3`. The app reads it from there.

- Every pull request that changes the app raises both parts: the version, and the build number after the plus sign. Android needs the build number to accept an update. The `App` workflow fails if either is not raised.
- Pull requests that change only documentation do not need it. No build is made for them.

## Release

Merging into `main` publishes a release with that version. The `App` workflow does it once the tests and both builds pass. A release has:

| File | For |
| --- | --- |
| `PocketFolio-<version>-android-arm64-v8a.apk` | Most Android phones |
| `PocketFolio-<version>-android-armeabi-v7a.apk` | Older, 32-bit Android phones |
| `PocketFolio-<version>-windows-x64-setup.exe` | Windows 10 and 11 |
| `update.json` | Read by the app. It names the version, and each file's size and SHA-256 value |

If the workflow says that a version is already released, raise the version in a new pull request.

Pull requests build the same files, under "Artifacts" on the run, but do not publish them.

## How the app updates itself

1. Each time it is opened, the app reads `update.json` from the newest release. Android often keeps an app running after the user leaves it, so coming back to the app counts too, if the last answer is at least 10 minutes old. The user can turn this off, or check at any time, in Settings. Being offline is not reported.
2. If the version is newer, the app asks. It asks only on the main screen, never over a document or a scan. After "Later" it asks again at the next start.
3. It downloads the file for the kind of build that is running, and deletes it if the size or the SHA-256 value is wrong.
4. **Android:** the system installer opens and asks the user to confirm. The first time, Android also asks the user to allow installs from PocketFolio. Android refuses a file that is not signed with the same key as the installed app.
5. **Windows:** a running program cannot replace its own files, so the app starts the installer and closes. The installer replaces the files and opens the app again.

Documents and settings are kept. The code is in `lib/updates/`.

## Windows installer

`windows/installer/pocketfolio.iss` makes it with [Inno Setup](https://jrsoftware.org/isinfo.php). It installs for the current user, so updates need no administrator password. The workflow installs the app, then installs again while it is open, and checks that it closes and opens again.

The installer has no Windows code signature, so Windows may warn about an unknown publisher when it is downloaded with a browser.

## Android signing key

The key is made once and is kept out of the repository. The workflow reads it from two repository secrets:

| Secret | Contents |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | The key file (PKCS 12, alias `pocketfolio`), written as base64 |
| `ANDROID_KEYSTORE_PASSWORD` | Its password |

- Manula keeps a backup. If the key is lost, installed apps can never be updated again, only removed and installed anew.
- The workflow checks every signed file against the certificate in `RELEASE_CERTIFICATE`, which is public.
- Without the secrets, for example in a fork, the app is signed for testing only. Nothing can be released from `main` without them.
- Builds from before 0.1.2 used a test key. They have to be removed once before 0.1.2 can be installed, which deletes the documents inside them.

## Later: Google's developer verification

Google starts to [require verified developers](https://developer.android.com/developer-verification) for apps outside its store too. It applies in four countries since 30 September 2026 for some stores, and everywhere from 2027. The app's name and this key will have to be registered, or users will have to go through Android's longer steps for unverified apps.
