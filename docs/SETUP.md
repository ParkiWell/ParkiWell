# Run ParkiWell locally

You can build and run ParkiWell for Android or iOS using a public checkout.
The app starts in local-only mode with symptom tracking, medication schedules,
and Motion Coach.

## Requirements

- [Flutter 3.44.0](https://docs.flutter.dev/install), as pinned in
  [`.fvmrc`](../.fvmrc)
- Android Studio with the Android SDK and JDK 17 for Android development
- macOS with Xcode and CocoaPods for iOS development

From the repository root, check your toolchain and start the app.

```bash
flutter doctor
flutter pub get
flutter devices
flutter run
```

Flutter prompts you to select a device if more than one is available. Motion
Coach needs a front-facing camera for live practice. In a debug build on the
iOS Simulator, the exercise clip takes the place of the camera.

To explore the app with five weeks of sample records, run the demo build. It
fills in the records only when the app has no profile yet.

```bash
flutter run -t tool/demo_app.dart
```

To test sign-in, account sync, or community features, follow the
[optional Supabase setup](BACKEND_SETUP.md) using a project you control.
