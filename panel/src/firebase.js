// Firebase bağlantısı. `npm run dev` emulator'e (demo-burda), `npm run dev:prod` ve derleme gerçek projeye bağlanır.
// Gerçek projenin web yapılandırması .env.production.local'de VITE_FIREBASE_CONFIG (JSON) olarak durur.
import { initializeApp } from 'firebase/app';
import { connectAuthEmulator, getAuth } from 'firebase/auth';
import { connectFirestoreEmulator, getFirestore } from 'firebase/firestore';
import { connectFunctionsEmulator, getFunctions, httpsCallable } from 'firebase/functions';

export const emulator = import.meta.env.VITE_EMULATOR === '1';

const config = emulator
  ? { apiKey: 'demo-key', authDomain: 'demo-burda.firebaseapp.com', projectId: 'demo-burda', appId: 'demo-panel' }
  : JSON.parse(import.meta.env.VITE_FIREBASE_CONFIG ?? 'null');

if (!config) throw new Error('VITE_FIREBASE_CONFIG yok: .env.production.local dosyasına web uygulamasının yapılandırmasını yazın.');

export const app = initializeApp(config);
export const auth = getAuth(app);
auth.languageCode = 'tr'; // şifre belirleme e-postası Türkçe gider
export const db = getFirestore(app);
export const functions = getFunctions(app, 'europe-west3');

if (emulator) {
  const host = location.hostname;
  connectAuthEmulator(auth, `http://${host}:9099`, { disableWarnings: true });
  connectFirestoreEmulator(db, host, 8080);
  connectFunctionsEmulator(functions, host, 5001);
}

/** Callable Function; hata ayrıntısındaki sebep (details.reason) e.reason olarak gelir. */
export const call = async (name, data) => {
  try {
    return (await httpsCallable(functions, name)(data)).data;
  } catch (e) {
    if (e.code === 'functions/internal' && /\[0\]$/.test(e.message)) e.code = 'functions/unavailable'; // istek sunucuya hiç varmadı
    e.reason = e.details?.reason ?? e.message;
    throw e;
  }
};
