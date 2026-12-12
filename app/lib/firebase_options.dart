// burda-yoklama projesinin uygulama ayarları. FlutterFire CLI'ın ürettiği biçimde; `flutterfire configure`
// iOS ayar dosyasını Xcode projesine eklerken (xcodeproj Ruby paketi) durduğu için kayıtlı uygulamaların
// GoogleService-Info.plist ve google-services.json dosyalarından üretildi. Gizli değil: istemci kimlikleri.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) throw UnsupportedError('Web için ayar yok.');
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError(
          'Bu platform için ayar yok: $defaultTargetPlatform',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDYuJsHCmH8IWRsllHTOXgQWXpawgA05zo',
    appId: '1:987516112266:android:25aa21c42694b06555cc73',
    messagingSenderId: '987516112266',
    projectId: 'burda-yoklama',
    storageBucket: 'burda-yoklama.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyCluThjTp3OjXd5rjib1qGLmB4LPXdokYM',
    appId: '1:987516112266:ios:04ecda77ad72791a55cc73',
    messagingSenderId: '987516112266',
    projectId: 'burda-yoklama',
    storageBucket: 'burda-yoklama.firebasestorage.app',
    iosBundleId: 'app.burda.burda',
  );
}
