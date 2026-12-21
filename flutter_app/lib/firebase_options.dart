// File generated from ios/Runner/GoogleService-Info.plist for project accounting-4a3a1
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for web.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDQarPVA4MRiKK82P67SKh_OQopsAUL4bg',
    appId: '1:756150522256:ios:20b5580f518cd6d8d7e315',
    messagingSenderId: '756150522256',
    projectId: 'accounting-4a3a1',
    storageBucket: 'accounting-4a3a1.firebasestorage.app',
    iosClientId: '756150522256-li35alpavmikjk9qijsemvcn5qr9jpvk.apps.googleusercontent.com',
    iosBundleId: 'com.miaoquick.ledgerflowIos',
  );
}
