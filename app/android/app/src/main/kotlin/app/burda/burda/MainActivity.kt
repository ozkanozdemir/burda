package app.burda.burda

import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.spec.ECGenParameterSpec

class MainActivity : FlutterActivity() {
    private val cm by lazy { getSystemService(ConnectivityManager::class.java) }
    private val main = Handler(Looper.getMainLooper())
    private var callback: ConnectivityManager.NetworkCallback? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val messenger = engine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "burda/wifi").setMethodCallHandler { call, result ->
            when (call.method) {
                "connect" -> connect(
                    call.argument<String>("ssid")!!,
                    call.argument<String>("pass")!!,
                    call.argument<Int>("timeoutMs") ?: 15000,
                    result,
                )
                "release" -> {
                    releaseNetwork()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "burda/key").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "publicKey" -> result.success(PhoneKey.publicKey())
                    "reset" -> {
                        PhoneKey.reset()
                        result.success(null)
                    }
                    "sign" -> result.success(PhoneKey.sign(call.argument<ByteArray>("data")!!))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("key", e.message, null)
            }
        }
    }

    // Android 10+: ağ yalnızca bu uygulamaya açılır, mobil veri varsayılan kalır.
    // Sistem bağlanmadan önce onay penceresi gösterir (R3).
    private fun connect(ssid: String, pass: String, timeoutMs: Int, result: MethodChannel.Result) {
        releaseNetwork()
        val spec = WifiNetworkSpecifier.Builder().setSsid(ssid).setWpa2Passphrase(pass).build()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(spec)
            .build()

        var answered = false
        fun answer(error: String?) {
            main.post {
                if (answered) return@post
                answered = true
                if (error == null) result.success(null) else result.error(error, null, null)
            }
        }

        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                // Dart'ın soketleri bu ağdan çıksın.
                cm.bindProcessToNetwork(network)
                answer(null)
            }

            // Süre doldu, ağ bulunamadı ya da kullanıcı onay penceresini kapattı.
            override fun onUnavailable() {
                answer("unavailable")
            }
        }
        callback = cb
        cm.requestNetwork(request, cb, timeoutMs)
    }

    private fun releaseNetwork() {
        cm.bindProcessToNetwork(null)
        callback?.let {
            try {
                cm.unregisterNetworkCallback(it)
            } catch (_: IllegalArgumentException) {
            }
        }
        callback = null
    }

    override fun onDestroy() {
        releaseNetwork()
        super.onDestroy()
    }
}

// Telefona bağlı P-256 anahtarı. Gizli anahtar Android Keystore'dan çıkmaz (PROJE.md §3.3).
object PhoneKey {
    private const val ALIAS = "burda-phone-key"

    private fun entry(): KeyStore.PrivateKeyEntry {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (!ks.containsAlias(ALIAS)) {
            val gen = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
            gen.initialize(
                KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                    .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                    .setDigests(KeyProperties.DIGEST_SHA256)
                    .build()
            )
            gen.generateKeyPair()
        }
        return ks.getEntry(ALIAS, null) as KeyStore.PrivateKeyEntry
    }

    // Anahtarı siler; bir sonraki istekte yenisi üretilir. Kaldırılan telefonun yeniden eşleşmesi için.
    fun reset() {
        KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry(ALIAS)
    }

    // 91 baytlık SubjectPublicKeyInfo (DER).
    fun publicKey(): ByteArray = entry().certificate.publicKey.encoded

    // DER ECDSA imzası, SHA-256.
    fun sign(data: ByteArray): ByteArray = Signature.getInstance("SHA256withECDSA").run {
        initSign(entry().privateKey)
        update(data)
        sign()
    }
}
