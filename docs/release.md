# Releasing FinFlow (step 8.2)

## 1. Create the upload key (once)

Keep the key and its passwords safe and private: losing them means asking Google to reset the upload key.

```powershell
mkdir D:\keys
keytool -genkey -v -keystore D:\keys\finflow-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Create `android/key.properties` (already in `.gitignore`, never commit it):

```properties
storeFile=D:/keys/finflow-upload.jks
storePassword=YOUR_STORE_PASSWORD
keyAlias=upload
keyPassword=YOUR_KEY_PASSWORD
```

`flutter build appbundle --release` now signs with it. Without the file (or the CI variables below) release builds use the debug key, so `flutter run --release` still works.

## 2. Firebase fingerprints

```powershell
keytool -list -v -keystore D:\keys\finflow-upload.jks -alias upload
```

Add the upload key's **SHA-1 and SHA-256** in Firebase → Project settings → Android app. After the first upload, also add the **App signing key** SHA-1/SHA-256 from Play Console → Test and release → App integrity (Google Sign-In and App Check Play Integrity need it).

## 3. GitHub secrets (Settings → Secrets and variables → Actions)

| Secret | Value |
|---|---|
| `FINFLOW_KEYSTORE_BASE64` | `[Convert]::ToBase64String([IO.File]::ReadAllBytes("D:\keys\finflow-upload.jks"))` in PowerShell |
| `FINFLOW_KEYSTORE_PASSWORD` | store password |
| `FINFLOW_KEY_ALIAS` | `upload` |
| `FINFLOW_KEY_PASSWORD` | key password |

## 4. Release workflow

Create `.github/workflows/release.yml`:

```yaml
name: Release

on:
  push:
    tags: ['v*.*.*']
  workflow_dispatch:

jobs:
  build-release-aab:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - uses: subosito/flutter-action@v2
        with:
          flutter-version: '3.44.0'
          channel: 'stable'
          cache: true

      - uses: actions/setup-java@v4
        with:
          distribution: 'temurin'
          java-version: '17'

      - name: Install dependencies
        run: flutter pub get

      - name: Test
        run: flutter test

      - name: Restore upload key
        env:
          KEYSTORE_BASE64: ${{ secrets.FINFLOW_KEYSTORE_BASE64 }}
        run: echo "$KEYSTORE_BASE64" | base64 -d > "$RUNNER_TEMP/upload.jks"

      - name: Version from the tag
        run: |
          if [[ "$GITHUB_REF" == refs/tags/v* ]]; then
            echo "BUILD_NAME=${GITHUB_REF_NAME#v}" >> "$GITHUB_ENV"
          else
            echo "BUILD_NAME=0.0.${GITHUB_RUN_NUMBER}-dev" >> "$GITHUB_ENV"
          fi
          echo "BUILD_NUMBER=$((GITHUB_RUN_NUMBER + 100))" >> "$GITHUB_ENV"

      - name: Build signed app bundle
        env:
          FINFLOW_KEYSTORE_PATH: ${{ runner.temp }}/upload.jks
          FINFLOW_KEYSTORE_PASSWORD: ${{ secrets.FINFLOW_KEYSTORE_PASSWORD }}
          FINFLOW_KEY_ALIAS: ${{ secrets.FINFLOW_KEY_ALIAS }}
          FINFLOW_KEY_PASSWORD: ${{ secrets.FINFLOW_KEY_PASSWORD }}
        run: >
          flutter build appbundle --release
          --build-name "$BUILD_NAME" --build-number "$BUILD_NUMBER"

      - uses: actions/upload-artifact@v4
        with:
          name: finflow-${{ env.BUILD_NAME }}-aab
          path: build/app/outputs/bundle/release/app-release.aab
```

## 5. Cutting a release

```powershell
git switch master
git pull
git tag v1.0.0
git push origin v1.0.0
```

The workflow builds `app-release.aab` with version name `1.0.0` and a version code that always goes up (run number + 100). Download it from the run's Artifacts and upload it in Play Console → Test and release → Closed testing.
