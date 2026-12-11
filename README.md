# SwipeClean

## Get the APK (no installs needed)
1. Create a free GitHub account → New repository (e.g. `swipeclean`).
2. Upload everything in this folder (keep `.github/workflows/build.yml`).
3. Open the **Actions** tab → "Build SwipeClean APK" runs automatically (~5–8 min).
4. When green, open the repo's **Releases** (right sidebar) → download `app-release.apk`.
   That page URL is your direct install link; open it on your phone.
5. Allow "Install unknown apps" for your browser when Android asks.

## Or build locally
flutter create --platforms=android --project-name swipeclean app
cp pubspec.yaml app/ && cp lib/main.dart app/lib/
(add the permissions from build.yml to app/android/app/src/main/AndroidManifest.xml)
cd app && flutter pub get && flutter build apk --release
